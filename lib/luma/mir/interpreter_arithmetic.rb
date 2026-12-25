# frozen_string_literal: true

module Luma
  module MIR
    class Interpreter
      # 整数の二項演算(Interpreterが使う)。除算・剰余は設計書の規則(0方向への切り捨て)を持つ IntMath を使い、Rubyの `/` `%` を転用しない。
      module Arithmetic
        COMPARE = { eq: :==, ne: :!=, lt: :<, le: :<=, gt: :>, ge: :>= }.freeze
        ARITHMETIC = { add: :+, sub: :-, mul: :* }.freeze

        private

        # Unary(符号反転)と Binary。
        def compute(instruction, values)
          instruction.is_a?(Unary) ? negate(instruction, values) : binary(instruction, values)
        end

        def negate(instruction, values) = -values.fetch(instruction.source)

        # 固定表の演算子名だけを使う。div/remの除数は、直前の分岐が0でないと確かめている。
        def binary(instruction, values)
          left = values.fetch(instruction.left)
          right = values.fetch(instruction.right)
          case instruction.op
          when :div then IntMath.div(left, right)
          when :rem then IntMath.rem(left, right)
          when *ARITHMETIC.keys then left.public_send(ARITHMETIC.fetch(instruction.op), right)
          else left.public_send(COMPARE.fetch(instruction.op), right)
          end
        end
      end
    end
  end
end
