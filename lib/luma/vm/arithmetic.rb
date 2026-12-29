# frozen_string_literal: true

module Luma
  class VM
    # 二項の算術・比較と、Intの除算・剰余(ゼロ除算はtrap。ADR 0008)。VMが使う。
    module Arithmetic
      private

      # 演算子名の表引きと public_send を避け、opcode ごとに直接演算する。
      def binary(opcode)
        right = @stack.pop
        left = @stack.pop
        push(
          case opcode
          when :ADD then left + right
          when :SUB then left - right
          when :MUL then left * right
          when :EQ then left == right
          when :NE then left != right
          when :LT then left < right
          when :LE then left <= right
          when :GT then left > right
          else left >= right # GE
          end
        )
      end

      def divide(opcode, span)
        right = @stack.pop
        left = @stack.pop
        raise Trap.division_by_zero(span, opcode == :DIV ? "/" : "%") if right.zero?

        push(opcode == :DIV ? IntMath.div(left, right) : IntMath.rem(left, right))
      end
    end
  end
end
