# frozen_string_literal: true

module Luma
  module Native
    # CodeGen が使う、演算(単項・二項・比較・除算)と呼出しの命令の生成。
    module CodeGenOperations
      OPERATORS = { div: "/", rem: "%" }.freeze

      private

      def emit_neg(instruction)
        load(instruction.source)
        @asm.neg_r(:rax)
        @asm.jcc(:o, :overflow)
        store(instruction.dest)
      end

      def emit_binary(instruction)
        op = instruction.op
        load(instruction.left)
        load(instruction.right, :rcx)
        if CodeGenValidation::COMPARISONS.key?(op)
          emit_compare(op)
        elsif %i[add sub].include?(op)
          @asm.alu_rr(alu_for(op), :rax, :rcx)
          @asm.jcc(:o, :overflow)
        elsif op == :mul
          @asm.sar_ri(:rax, 1)
          @asm.imul_rr(:rax, :rcx)
          @asm.jcc(:o, :overflow)
        else
          emit_divide(instruction)
        end
        store(instruction.dest)
      end

      def emit_compare(operator)
        @asm.alu_rr(:cmp, :rax, :rcx)
        @asm.setcc(condition_for(operator))
        @asm.movzx_eax_al
      end

      # 除算・剰余。idiv は 0 方向へ切り捨て、剰余は被除数と同じ符号(VM と同じ)。MIR は直前の分岐で 0 を除くが、手書きの MIR でも
      # CPU 例外(SIGFPE)にならないよう、ここでも 0 を検査して LUMA-R001 でtrapする。商のあふれ(-2^62 / -1)は jo で検出する。
      def emit_divide(instruction)
        operator = OPERATORS.fetch(instruction.op)
        @asm.sar_ri(:rcx, 1)
        @asm.test_rr(:rcx, :rcx)
        @asm.jcc(:e, trap_label(Luma::Trap.division_by_zero(instruction.span, operator).diagnostic))
        @asm.sar_ri(:rax, 1)
        @asm.cqo
        @asm.idiv_r(:rcx)
        @asm.mov_rr(:rax, :rdx) if instruction.op == :rem
        @asm.alu_rr(:add, :rax, :rax)
        @asm.jcc(:o, :overflow) if instruction.op == :div
      end

      def emit_call(instruction)
        instruction.arguments.each do |argument|
          load(argument)
          @asm.push(:rax)
        end
        @asm.alu_ri(:cmp, :r15, MAX_CALL_DEPTH)
        @asm.jcc(:ae, trap_label(Luma::Trap.stack_overflow(instruction.span).diagnostic))
        @asm.alu_ri(:add, :r15, 1)
        @asm.call(function_label(@functions.fetch(instruction.callee)))
        @asm.alu_ri(:sub, :r15, 1)
        @asm.alu_ri(:add, :rsp, 8 * instruction.arguments.length) unless instruction.arguments.empty?
        store(instruction.dest)
      end

      def emit_terminator(function, terminator)
        case terminator
        when MIR::Jump then @asm.jmp(block_label(function, terminator.target))
        when MIR::Branch
          load(terminator.condition)
          @asm.test_rr(:rax, :rax)
          @asm.jcc(:ne, block_label(function, terminator.then_target))
          @asm.jmp(block_label(function, terminator.else_target))
        when MIR::Return
          load(terminator.value)
          @asm.mov_rr(:rsp, :rbp)
          @asm.pop(:rbp)
          @asm.ret
        else
          operator = terminator.operator
          @asm.jmp(trap_label(Luma::Trap.division_by_zero(terminator.span, operator).diagnostic))
        end
      end
    end
  end
end
