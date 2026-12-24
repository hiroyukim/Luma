# frozen_string_literal: true

module Luma
  class Compiler
    # 列挙型表の作成と、コンストラクタ・case/in・try のコード生成(ADR 0018・0019)。
    # 列挙型表は型検査が単相化した具体的な型の表(:"Option[Int]" など)。コンストラクタは (型の記号, 名前) で引く。
    module Enums
      Variant = Struct.new(:enum, :index)

      private

      def enum_types(table)
        table.map { |name, variants| Bytecode::EnumType.new(name: name, variants: variants) }
      end

      # 型の記号 => {コンストラクタ名 => Variant(列挙型表の添字, コンストラクタの添字)}。
      def variant_table(types)
        types.each_with_index.to_h do |type, enum|
          [type.name.to_sym, type.variants.each_with_index.to_h { |(name, _), i| [name, Variant.new(enum, i)] }]
        end
      end

      # 型付きノードがコンストラクタ(引数なしのVarか呼出し)なら、そのVariant。ローカル参照・関数呼出しならnil。
      # 関数名・ローカル名はコンストラクタ名と衝突しない(型検査済み)ので、型と名前で決まる。
      def variant_for(typed) = @variants[typed.type]&.fetch(typed.node.name, nil)

      def emit_var(typed)
        variant = variant_for(typed)
        return emit(:LOAD_LOCAL, @slots.fetch(typed.node.name), typed.span) unless variant

        emit(:NEW_VARIANT, [variant.enum, variant.index], typed.span)
      end

      # 引数をソース順(=評価順)に積んでから NEW_VARIANT。
      def emit_variant_call(typed, variant)
        typed.children.each { |arg| emit_node(arg) }
        emit(:NEW_VARIANT, [variant.enum, variant.index], typed.span)
      end

      # `try(operand)` の脱糖(設計書3.6): `case operand / in Ok(v) -> v / in Err(e) -> return Err(e)`。
      # Errの腕は、式の途中(値スタックに途中の値が残る位置)でも関数から戻れるよう RETURN_UNWIND を使う。
      # 戻り値のErrは、関数の戻り型(Okの型が違ってよい)のErrとして作り直す。
      def emit_try(typed)
        operand = typed.children.first
        span = typed.span
        emit_node(operand)
        hidden = new_slot
        emit(:STORE_LOCAL, hidden, span)
        ok = variant_of(operand.type, "Ok")
        to_err = emit_variant_test(span, ok, hidden)
        emit_variant_field(hidden, ok, span)
        to_end = emit(:JUMP, nil, span)
        patch(to_err)
        emit_early_err(hidden, variant_of(operand.type, "Err"), span)
        patch(to_end)
      end

      def emit_variant_field(hidden, variant, span)
        emit(:LOAD_LOCAL, hidden, span)
        emit(:GET_VARIANT_FIELD, [variant.enum, variant.index, 0], span)
      end

      def emit_early_err(hidden, err, span)
        emit_variant_field(hidden, err, span)
        returned = variant_of(@return_type, "Err")
        emit(:NEW_VARIANT, [returned.enum, returned.index], span)
        emit(:RETURN_UNWIND, nil, span)
      end

      def variant_of(type, name) = @variants.fetch(type).fetch(name)

      def emit_enum_expr(typed)
        case typed.node
        when AST::Try then emit_try(typed)
        when AST::Defer then emit_defer(typed)
        when AST::DoBlock then emit_do_block(typed) # 呼出しの末尾の引数(閉包)として積む(ADR 0021)
        else emit_case(typed)
        end
      end

      # 対象を評価して隠しslotに置き、腕を上から順に試す。網羅済みで else の無い case は、最後の腕の判定を省く
      # (型検査が他の変種を除外済みなので、到達しない分岐を作らない)。
      def emit_case(typed)
        node = typed.node
        raise ArgumentError, "unknown AST node: #{node.class}" unless node.is_a?(AST::Case)

        subject, *bodies = typed.children
        variants = @variants.fetch(subject.type)
        emit_node(subject)
        hidden = new_slot
        emit(:STORE_LOCAL, hidden, node.span)
        exits = node.arms.each_with_index.map do |arm, i|
          emit_arm(arm, bodies[i], [hidden, variants], last: i == node.arms.length - 1)
        end
        exits.compact.each { |jump| patch(jump) }
      end

      # 戻り値は、case の終わりへ飛ぶJUMPの番号(最後の腕は続けて流れるのでnil)。
      def emit_arm(arm, body, (hidden, variants), last:)
        skip = nil
        if arm.pattern
          variant = variants.fetch(arm.pattern.name)
          skip = emit_variant_test(arm.pattern.span, variant, hidden) unless last
          scope = emit_bindings(arm.pattern, variant, hidden)
        end
        emit_node(body)
        restore_slots(scope)
        exit_jump = emit(:JUMP, nil, arm.span) unless last
        patch(skip) if skip
        exit_jump
      end

      # 隠しslotの値が variant かを判定し、違えば飛ぶJUMP_IF_FALSEの番号を返す。
      def emit_variant_test(span, variant, hidden)
        emit(:LOAD_LOCAL, hidden, span)
        emit(:IS_VARIANT, [variant.enum, variant.index], span)
        emit(:JUMP_IF_FALSE, nil, span)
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
