# frozen_string_literal: true

module Luma
  # Intの除算・剰余の意味。Rubyの `/` `%` は床方向なので、そのまま使わず0方向へ切り捨てる(設計書3.1節)。
  # 参照評価器とVMが同じ実装を共有し、意味のずれを避ける。
  module IntMath
    module_function

    # 0方向へ切り捨てる除算。b == 0 の判定は呼出し側(trap)の責務。
    def div(left, right)
      quotient = left.abs / right.abs
      left.negative? == right.negative? ? quotient : -quotient
    end

    # a == div(a, b) * b + rem(a, b) を満たす。符号は被除数に従う。
    def rem(left, right)
      left - (div(left, right) * right)
    end
  end
end
