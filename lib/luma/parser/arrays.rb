# frozen_string_literal: true

module Luma
  class Parser
    # 配列リテラル(ADR 0017)。添字とメソッド呼出しは後置の式(Expressions)が扱う。
    module Arrays
      include Cursor

      private

      # 配列リテラル `[e1, e2]`。`[` の内部の改行は継続する(設計書3.6)。末尾のカンマは許さない。
      def parse_array_literal
        open = advance
        @paren_depth += 1
        elements = []
        unless peek.type == :rbracket
          elements << parse_expression
          elements << parse_expression while accept?(:comma)
        end
        close = close_bracket("array literal")
        AST::ArrayLit.new(elements: elements, span: join(open.span, close.span))
      end
    end
  end
end
