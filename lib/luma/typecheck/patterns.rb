# frozen_string_literal: true

module Luma
  class TypeChecker
    # パターンの解決と束縛のスコープ(ADR 0016・0018)。Casesが使う。
    module Patterns
      WILDCARD = "_"

      private

      def resolve_pattern(pattern, info, seen)
        ctor = pattern_ctor(pattern, info)
        fail_at("LUMA-T017", "unreachable arm: '#{ctor.name}' is already matched", pattern.span) if seen.key?(ctor.name)
        return ctor if pattern.bindings.length == ctor.types.length

        fail_at("LUMA-T018", "constructor '#{ctor.name}' has #{ctor.types.length} argument(s), " \
                             "the pattern names #{pattern.bindings.length}", pattern.span)
      end

      def pattern_ctor(pattern, info)
        decl = @ctors[pattern.name]
        fail_at("LUMA-T018", "unknown constructor '#{pattern.name}'", pattern.span) unless decl
        return info.variants.fetch(decl.name) if decl.template == info.template

        fail_at("LUMA-T018", "constructor '#{decl.name}' belongs to #{decl.template}, not #{info.template}",
                pattern.span)
      end

      # 束縛はその腕の中だけで有効。外側の同名ローカルは腕の間だけ隠し、終わったら元の型と代入状態に戻す。
      def with_bindings(pattern, ctor)
        saved = bind_pattern(pattern, ctor)
        yield
      ensure
        saved&.reverse_each { |name, had_type, type, had_flow| restore_binding(name, had_type, type, had_flow) }
      end

      def bind_pattern(pattern, ctor)
        names = []
        saved = []
        pattern.bindings.zip(ctor.types).each do |binding, type|
          next if binding.name == WILDCARD

          check_binding_name(binding, names)
          names << binding.name
          saved << [binding.name, @vars.key?(binding.name), @vars[binding.name], @flow&.include?(binding.name)]
          bind(binding.name, type)
        end
        saved
      end

      def check_binding_name(binding, names)
        reject_constructor_name(binding.name, binding.span)
        if names.include?(binding.name)
          fail_at("LUMA-T005", "'#{binding.name}' is bound twice in this pattern", binding.span)
        end
        return unless @vars.key?(binding.name)

        warn_at("LUMA-W001", "pattern binding '#{binding.name}' hides a local of the same name", binding.span)
      end

      def restore_binding(name, had_type, type, had_flow)
        if had_type
          @vars[name] = type
        else
          @vars.delete(name)
        end
        @flow&.delete(name) unless had_flow
      end
    end
  end
end
