# frozen_string_literal: true

require_relative "program"

module Luma
  module Bytecode
    # 実行前のバイトコード検証(設計書5節)。M3は直線コード(分岐・ローカル無し)のみ対象。
    # 分岐合流・ローカル初期化の検査はM4で命令を足すときに拡張する。
    # 成功すると同じProgramを返し、失敗すると最初の違反をCompileError(安定code LUMA-V0xx)で中断する。
    class Verifier
      # opcode => [operand有無, 取り出す個数, 積む個数]
      SHAPES = {
        CONST: [true, 0, 1], NEG: [false, 1, 1],
        ADD: [false, 2, 1], SUB: [false, 2, 1], MUL: [false, 2, 1], DIV: [false, 2, 1], REM: [false, 2, 1],
        HALT: [false, 0, 0]
      }.freeze

      def verify(program)
        check_tables(program)
        height = 0
        halted = false
        program.instructions.each_with_index do |ins, index|
          fail_at(program, index, "LUMA-V005", "instruction after HALT") if halted
          height = check_instruction(program, ins, index, height)
          halted = ins.opcode == :HALT
        end
        fail_at(program, program.instructions.length - 1, "LUMA-V005", "bytecode does not end with HALT") unless halted
        program
      end

      private

      def check_tables(program)
        return if program.spans.length == program.instructions.length

        raise CompileError, Diagnostic.new(code: "LUMA-V006", message: "spans table length differs from instructions",
                                           primary_span: nil)
      end

      def check_instruction(program, ins, index, height)
        shape = SHAPES[ins.opcode]
        fail_at(program, index, "LUMA-V001", "unknown opcode: #{ins.opcode.inspect}") unless shape
        check_operand(program, ins, index, shape.first)
        pops = shape[1]
        if height < pops
          fail_at(program, index, "LUMA-V003", "stack underflow at #{ins.opcode}: needs #{pops}, has #{height}")
        end
        height = height - pops + shape[2]
        if ins.opcode == :HALT && height != 1
          fail_at(program, index, "LUMA-V004", "HALT expects exactly one value, got #{height}")
        end
        height
      end

      def check_operand(program, ins, index, needs_operand)
        if needs_operand
          unless ins.operand.is_a?(Integer) && ins.operand >= 0 && ins.operand < program.constants.length
            fail_at(program, index, "LUMA-V002", "#{ins.opcode} operand #{ins.operand.inspect} is outside constants")
          end
        elsif !ins.operand.nil?
          fail_at(program, index, "LUMA-V002", "#{ins.opcode} takes no operand")
        end
      end

      def fail_at(program, index, code, message)
        span = index >= 0 ? program.spans[index] : nil
        raise CompileError, Diagnostic.new(code: code, message: message, primary_span: span)
      end
    end
  end
end
