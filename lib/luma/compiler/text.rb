# frozen_string_literal: true

module Luma
  class Compiler
    # 定数リテラルと文字列補間のコード生成(ADR 0012)。Compilerが使う。
    module Text
      private

      def emit_constant(node) = emit(:CONST, add_constant(node.value), node.span)

      # 部分を左から右に積み、String以外はTO_Sで表示変換して、CONCAT nで1つの文字列にする(設計書3.6)。
      def emit_interpolation(typed)
        typed.children.each do |part|
          emit_node(part)
          emit(:TO_S, nil, part.span) unless part.type == :String
        end
        emit(:CONCAT, typed.children.length, typed.span)
      end
    end
  end
end
