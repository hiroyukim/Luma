# frozen_string_literal: true

module Luma
  class TypeChecker
    # 実装(`impl`)とインターフェースの一致の検査と、メソッド呼出しの静的な解決(Issue #22、ADR 0026)。
    module Impls
      private

      # 署名が出そろった後に、各実装がインターフェースと過不足なく一致するかを調べる(T063・T065・T064)。
      def check_impl_conformance(program)
        program.items.grep(AST::ImplDef).each do |impl|
          interface = @interfaces.fetch(impl.interface)
          impl.defs.each { |definition| check_impl_method(impl, interface, definition) }
          missing = interface.signatures.keys - impl.defs.map(&:name)
          next if missing.empty?

          fail_at("LUMA-T064", "impl of '#{impl.interface}' for '#{impl.type.name}' lacks method(s): " \
                               "#{missing.join(', ')}", impl.span)
        end
      end

      def check_impl_method(impl, interface, definition)
        expected = interface.signatures[definition.name]
        fail_at("LUMA-T063", "'#{impl.interface}' has no method '#{definition.name}'", definition.span) unless expected
        actual = method_signature(impl, definition)
        return if actual == expected

        fail_at("LUMA-T065", "method '#{definition.name}' of '#{impl.interface}' must be #{describe_sig(expected)}, " \
                             "but is #{describe_sig(actual)}", definition.span)
      end

      # 下げた関数の署名から、暗黙の `self` を除いたもの。
      def method_signature(impl, definition)
        sig = @functions.fetch(Luma::Interfaces.function_name(impl.type.name, impl.interface, definition.name))
        Signature.new(sig.params.drop(1), sig.return_type)
      end

      def describe_sig(sig) = "(#{sig.params.join(', ')}): #{sig.return_type}"

      # `object.name(args)` の対象が、実装を持つ型のとき。実装のメソッドの関数への通常の呼出しとして検査する。
      def check_impl_call(node, object)
        entry = find_method(node, object)
        sig = @functions.fetch(entry.function)
        fail_at("LUMA-T044", "method '#{node.name}' does not take a block", node.block.span) if node.block
        args = check_method_arguments(node, sig.params.drop(1))
        call = AST::Call.new(name: entry.function, arguments: [node.object, *node.arguments], span: node.span)
        TypedNode.new(call, sig.return_type, [object, *args])
      end

      # 境界つきの不透明な型 `T` へのメソッド呼出し(ADR 0080・0087)。境界のインターフェースのメソッドだけを呼べる。
      # この検査の結果は捨てられる(sandboxed)。実行される形は、単相化後の具体型への `Type@Iface.method` の呼出し。
      def check_bounded_call(node, object)
        interface = @opaque_bounds.fetch(object.type.to_s)
        sig = @interfaces.fetch(interface).signatures[node.name]
        unless sig
          fail_at("LUMA-T001", "method '#{node.name}' is not declared by interface '#{interface}', the bound of " \
                               "type parameter '#{object.type}'", node.object.span)
        end
        fail_at("LUMA-T044", "method '#{node.name}' does not take a block", node.block.span) if node.block
        args = check_method_arguments(node, sig.params)
        TypedNode.new(node, sig.return_type, [object, *args])
      end

      def find_method(node, object)
        entries = @methods.dig(object.type.to_s, node.name)
        fail_at("LUMA-T002", "type '#{object.type}' has no method '#{node.name}'", node.span) unless entries
        return entries.first if entries.length == 1

        fail_at("LUMA-T066", "method '#{node.name}' of '#{object.type}' is ambiguous: it is defined by " \
                             "#{entries.map(&:interface).join(' and ')}", node.span)
      end

      def check_method_arguments(node, params)
        if node.arguments.length != params.length
          fail_at("LUMA-T009", "method '#{node.name}' takes #{params.length} argument(s), " \
                               "got #{node.arguments.length}", node.span)
        end
        node.arguments.zip(params).map do |arg, type|
          expect_type(check_expr(arg, type), type, "argument of '#{node.name}'")
        end
      end
    end
  end
end
