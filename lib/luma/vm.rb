# frozen_string_literal: true

require_relative "int_math"
require_relative "execution_result"
require_relative "bytecode/verifier"

module Luma
  # スタックVM。式モード(HALTで最終値1個)のみ。実行前に必ずVerifierで検証し、不正なバイトコードは
  # CompileError(LUMA-V0xx)で拒否する(trapとは区別する)。traceはIOを渡したときだけ出力し、結果には影響しない。
  class VM
    ARITHMETIC = {
      ADD: ->(a, b) { a + b },
      SUB: ->(a, b) { a - b },
      MUL: ->(a, b) { a * b }
    }.freeze

    def initialize(trace: nil)
      @trace = trace
    end

    def run(program)
      Bytecode::Verifier.new.verify(program)
      stack = []
      history = []
      program.instructions.each_with_index do |ins, index|
        return finish(stack, history) if ins.opcode == :HALT

        step(program, ins, index, stack)
        history << stack.dup.freeze
        trace_line(index, ins, stack)
      end
      raise ArgumentError, "bytecode ended without HALT"
    rescue Trap => e
      @trace&.puts("trap #{e.diagnostic.code}: #{e.diagnostic.message}")
      ExecutionResult.new(trap: e.diagnostic, stack_history: history)
    end

    private

    # 例: "0000 CONST 0  => [1]"。命令の実行後の値スタックを示す。
    def trace_line(index, ins, stack)
      @trace&.puts(format("%04d %-10s => [%s]", index, ins, stack.join(", ")))
    end

    def finish(stack, history)
      raise ArgumentError, "HALT expects exactly one value, got #{stack.length}" unless stack.length == 1

      ExecutionResult.new(value: stack.first, stack_history: history)
    end

    def step(program, ins, index, stack)
      case ins.opcode
      when :CONST then stack.push(program.constants.fetch(ins.operand))
      when :NEG then stack.push(-stack.pop)
      when :ADD, :SUB, :MUL then binary(stack, ARITHMETIC.fetch(ins.opcode))
      when :DIV, :REM then divide(stack, ins.opcode, program.spans[index])
      else raise ArgumentError, "unknown opcode: #{ins.opcode}"
      end
    end

    def binary(stack, operation)
      right = stack.pop
      left = stack.pop
      stack.push(operation.call(left, right))
    end

    def divide(stack, opcode, span)
      right = stack.pop
      left = stack.pop
      raise Trap.division_by_zero(span, opcode == :DIV ? "/" : "%") if right.zero?

      stack.push(opcode == :DIV ? IntMath.div(left, right) : IntMath.rem(left, right))
    end
  end
end
