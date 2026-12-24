# frozen_string_literal: true

module Luma
  module MIR
    class Lowering
      # 文字列(ヒープ値)の下げ方(ADR 0030)。Loweringが使う(値のID・型表などの状態はLoweringが持つ)。
      # 評価順は左から右: 補間の部分は先頭から順に評価し、すべて評価し終えてからConcatする。
      module HeapValues
        private

        # 即値の定数はConst、文字列はNewString(結果はRef型。実行のたびに割り当てる)。
        def lower_const(expr)
          return define(Const, expr.span, type: expr.type, value: expr.value) unless expr.value.is_a?(String)

          define(NewString, expr.span, type: expr.type, value: expr.value)
        end

        # 部分を左から右に評価し、String以外はToSで表示変換して、Concatで1つの文字列にする(設計書3.6)。
        def lower_interp(expr)
          parts = expr.parts.map do |part|
            value = lower_expr(part)
            part.type == expr.type ? value : define(ToS, part.span, type: expr.type, source: value)
          end
          define(Concat, expr.span, type: expr.type, parts: parts.freeze)
        end

        def lower_builtin(expr)
          source = lower_expr(expr.arguments.first)
          define(StrMeasure, expr.span, type: expr.type, op: expr.name.to_sym, source: source)
        end
      end
    end
  end
end
