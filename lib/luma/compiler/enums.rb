# frozen_string_literal: true

module Luma
  class Compiler
    # 列挙型表の作成と、コンストラクタ・case/in のコード生成(ADR 0018)。
    module Enums
      Variant = Struct.new(:enum, :index, :types)

      private

      def enum_type(definition)
        variants = definition.variants.map { |v| [v.name, v.types.map { |t| TypeChecker.type_symbol(t) }] }
        Bytecode::EnumType.new(name: definition.name, variants: variants)
      end

      # コンストラクタ名 => [列挙型表の添字, コンストラクタの添字]。名前は全体で一意(型検査済み)。
      def variant_table(definitions)
        definitions.each_with_index.with_object({}) do |(definition, enum), table|
          definition.variants.each_with_index { |v, i| table[v.name] = Variant.new(enum, i, v.types) }
        end
      end

      def emit_var(node)
        variant = @variants[node.name]
        return emit(:LOAD_LOCAL, @slots.fetch(node.name), node.span) unless variant

        emit(:NEW_VARIANT, [variant.enum, variant.index], node.span)
      end

      # 引数をソース順(=評価順)に積んでから NEW_VARIANT。
      def emit_variant_call(typed, variant)
        typed.children.each { |arg| emit_node(arg) }
        emit(:NEW_VARIANT, [variant.enum, variant.index], typed.span)
      end

      # 対象を評価して隠しslotに置き、腕を上から順に試す。網羅済みで else の無い case は、最後の腕の判定を省く
      # (型検査が他の変種を除外済みなので、到達しない分岐を作らない)。
      def emit_case(typed)
        node = typed.node
        raise ArgumentError, "unknown AST node: #{node.class}" unless node.is_a?(AST::Case)

        subject, *bodies = typed.children
        emit_node(subject)
        hidden = new_slot
        emit(:STORE_LOCAL, hidden, node.span)
        exits = node.arms.each_with_index.map do |arm, i|
          emit_arm(arm, bodies[i], hidden, last: i == node.arms.length - 1)
        end
        exits.compact.each { |jump| patch(jump) }
      end

      # 戻り値は、case の終わりへ飛ぶJUMPの番号(最後の腕は続けて流れるのでnil)。
      def emit_arm(arm, body, hidden, last:)
        skip = nil
        if arm.pattern
          variant = @variants.fetch(arm.pattern.name)
          skip = emit_variant_test(arm, variant, hidden) unless last
          scope = emit_bindings(arm.pattern, variant, hidden)
        end
        emit_node(body)
        restore_slots(scope)
        exit_jump = emit(:JUMP, nil, arm.span) unless last
        patch(skip) if skip
        exit_jump
      end

      def emit_variant_test(arm, variant, hidden)
        emit(:LOAD_LOCAL, hidden, arm.pattern.span)
        emit(:IS_VARIANT, [variant.enum, variant.index], arm.pattern.span)
        emit(:JUMP_IF_FALSE, nil, arm.pattern.span)
      end

      # 束縛ごとに新しいslotを割り当てる。同名の外側のローカルを隠すだけで書き換えない。
      # 戻り値は、腕の後に @slots を元に戻すための [名前, 元のslot または nil] の列。
      def emit_bindings(pattern, variant, hidden)
        pattern.bindings.each_with_index.filter_map do |binding, position|
          next if binding.name == "_"

          emit(:LOAD_LOCAL, hidden, binding.span)
          emit(:GET_VARIANT_FIELD, [variant.enum, variant.index, position], binding.span)
          saved = [binding.name, @slots[binding.name]]
          @slots[binding.name] = new_slot
          emit(:STORE_LOCAL, @slots[binding.name], binding.span)
          saved
        end
      end

      def restore_slots(saved)
        saved&.reverse_each do |name, slot|
          slot ? @slots[name] = slot : @slots.delete(name)
        end
      end
    end
  end
end
