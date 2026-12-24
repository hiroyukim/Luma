# frozen_string_literal: true

module Luma
  class VM
    # do ブロックと最小閉包(ADR 0021)。VMが使う。
    # 閉包は、本体の入口と、それを作ったフレームの組。ブロックを呼ぶと、そのフレームのローカルをそのまま使う
    # 新しいフレームを積む(外側のローカルを読み書きでき、引数と新しい名前は作った関数が確保した別のslotにある)。
    # 閉包は関数型の引数の位置にしか渡せず、返せず、配列や構造体にも入らない(第2級)ので、作ったフレームは
    # ブロックが動いている間かならず生きている(閉包を値として保存できない、ADR 0021)。
    module Blocks
      # 閉包: 本体の入口と、それを作ったフレーム。値スタックとローカルに載るが、GCのルートを増やさない
      # (作ったフレームは @frames にあり、そのローカルがすでにルート)。
      Closure = Struct.new(:entry, :frame) do
        def to_s = "<block@#{entry}>"
        alias_method :inspect, :to_s
      end

      private

      # 制御を移すブロックの命令。
      def block_control(program, ins, index)
        case ins.opcode
        when :MAKE_BLOCK then make_block(ins, index)
        when :CALL_BLOCK then call_block(program, ins, index)
        else end_block
        end
      end

      # 閉包を積んで、本体(BLOCK_ENDまで)を飛ばす。
      def make_block(ins, index)
        push(Closure.new(index + 1, @frames.last))
        ins.operand[0] + 1
      end

      # 引数は値スタックに積んだまま本体へ入る(本体が先頭で STORE_LOCAL する)。フレームの深さは関数の呼出しと
      # 同じ上限(R002)で数える。
      def call_block(program, ins, index)
        raise Trap.stack_overflow(program.spans[index]) if @frames.length - 1 >= MAX_CALL_DEPTH

        slot, argc = ins.operand
        closure = @frames.last.locals.fetch(slot)
        owner = closure.frame
        @frames << new_frame(owner.function, owner.locals, index + 1, @stack.length - argc)
        closure.entry
      end

      # 結果は値スタックの先頭に残したまま、呼出し元へ戻る。
      def end_block = @frames.pop.return_pc
    end
  end
end
