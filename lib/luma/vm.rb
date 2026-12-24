# frozen_string_literal: true

require_relative "int_math"
require_relative "execution_result"

module Luma
  # スタックVM。M2では式モード(HALTで最終値1個)のみ。Verifier(M3)はまだ無いので、
  # 不正なバイトコードは実装側の例外(ArgumentError)になり、trapとしては扱わない。
  class VM
    ARITHMETIC = {
      ADD: ->(a, b) { a + b },
      SUB: ->(a, b) { a - b },
      MUL: ->(a, b) { a * b }
    }.freeze

    def run(program)
      stack = []
      history = []
      program.instructions.each_with_index do |ins, index|
        return finish(stack, history) if ins.opcode == :HALT

        step(program, ins, index, stack)
        history << stack.dup.freeze
      end
      raise ArgumentError, "bytecode ended without HALT"
    rescue Trap => e
      ExecutionResult.new(trap: e.diagnostic, stack_history: history)
    end

    private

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
