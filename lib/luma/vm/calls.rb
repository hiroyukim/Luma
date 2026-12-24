# frozen_string_literal: true

module Luma
  class VM
    # 関数呼出しのフレーム(ADR 0008・0019)。VMが使う。
    module Calls
      private

      def new_frame(function, locals, return_pc, base) = Frame.new(function, locals, return_pc, base, [], [])

      # 引数を値スタックから取ってローカルのslot 0.. に置き、戻り先を保存して関数の入口へ進む。
      def call(program, ins, index)
        raise Trap.stack_overflow(program.spans[index]) if @frames.length - 1 >= MAX_CALL_DEPTH

        function = program.functions[ins.operand[0]]
        locals = Array.new(function.locals)
        function.arity.times { |i| locals[function.arity - 1 - i] = @stack.pop }
        @frames << new_frame(function, locals, index + 1, @stack.length)
        function.entry
      end

      # 戻り値(先頭の値)の下に残った、この呼出しの途中の値を捨てて戻る(ADR 0019)。
      def unwind_return(program)
        push(@stack.slice!(@frames.last.base..).last)
        return_from_call(program)
      end
    end
  end
end
