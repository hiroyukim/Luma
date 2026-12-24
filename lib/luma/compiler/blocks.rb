# frozen_string_literal: true

module Luma
  class Compiler
    # do ブロックと最小閉包のコード生成(ADR 0021)。ブロックの本体は、それを書いた関数の命令列の途中に置く
    # (defer と同じ。ローカルの slot をそのまま使うため)。`MAKE_BLOCK` が閉包(本体の入口と、いまのフレーム)を
    # 積んで本体を飛ばし、本体は引数を `STORE_LOCAL` で受けて、値を1つ残して `BLOCK_END` で終わる。
    module Blocks
      private

      # ブロックを値(閉包)として積む。引数と本体で作る名前は、新しい slot に置き、ブロックの外へは出さない。
      def emit_do_block(typed)
        node = typed.node
        span = node.span
        start = emit(:MAKE_BLOCK, nil, span)
        outer = @slots.dup
        slots = node.params.map { |param| @slots[param.name] = new_slot }
        slots.reverse_each { |slot| emit(:STORE_LOCAL, slot, span) } # 引数は積んだ順なので、最後の引数から取る
        emit_node(typed.children.first)
        finish = emit(:BLOCK_END, nil, span)
        @instructions[start] = Bytecode::Instruction.new(opcode: :MAKE_BLOCK,
                                                         operand: [finish, block_type_index(typed.type)])
        @slots = outer
      end

      def block_type_index(type)
        @block_types << type unless @block_types.include?(type)
        @block_types.index(type)
      end

      # 関数型のローカル(ブロック引数)の呼出し `block(x)`。閉包はそのslotにある。
      def emit_block_invoke(typed)
        typed.children.each { |arg| emit_node(arg) }
        emit(:CALL_BLOCK, [@slots.fetch(typed.node.name), typed.children.length], typed.span)
      end

      # `array.each do |item| ... end`: 配列と閉包を隠しslotに置き、添字を0から進めて、要素ごとにブロックを呼ぶ。
      # 長さは反復のたびに読む(ブロックが配列へ push しても、評価器と同じく増えた分まで回る)。
      def emit_each(typed)
        object, block = typed.children
        span = typed.node.span
        array = store_hidden(object, span)
        closure = store_hidden(block, span)
        index = new_slot
        emit(:CONST, add_constant(0), span)
        emit(:STORE_LOCAL, index, span)
        top = @instructions.length
        [[:LOAD_LOCAL, index], [:LOAD_LOCAL, array], [:ARRAY_LEN], [:LT]].each { |op, operand| emit(op, operand, span) }
        to_end = emit(:JUMP_IF_FALSE, nil, span)
        emit_each_step(array, closure, index, span)
        emit(:JUMP, top, span)
        patch(to_end)
        emit_unit(span)
      end

      def emit_each_step(array, closure, index, span)
        [[:LOAD_LOCAL, array], [:LOAD_LOCAL, index], [:INDEX_GET], [:CALL_BLOCK, [closure, 1]], [:POP],
         [:LOAD_LOCAL, index], [:CONST, add_constant(1)], [:ADD], [:STORE_LOCAL, index]].each do |op, operand|
          emit(op, operand, span)
        end
      end

      def store_hidden(typed, span)
        emit_node(typed)
        slot = new_slot
        emit(:STORE_LOCAL, slot, span)
        slot
      end
    end
  end
end
