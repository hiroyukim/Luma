# frozen_string_literal: true

module Luma
  class VM
    # 二項の算術・比較と、Intの除算・剰余(ゼロ除算はtrap。ADR 0008)。VMが使う。
    module Arithmetic
      private

      def binary(operation)
        right = @stack.pop
        left = @stack.pop
        push(left.public_send(operation, right))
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
