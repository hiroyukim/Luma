# frozen_string_literal: true

module Luma
  class Parser
    # トップレベルの関数定義 `def name(params): Type ... end`(設計書3.3)。
    module Definitions
      include Cursor

      private

      def parse_def
        keyword = advance
        name = expect(:identifier, "function name")
        params = peek.type == :lparen ? parse_params : []
        expect(:colon, "':' and a return type")
        return_type = parse_type
        require_separator("after the function header")
        body = in_body { parse_body }
        last = expect_end("'def'", keyword)
        AST::Def.new(name: name.lexeme, params: params, return_type: return_type, body: body,
                     span: join(keyword.span, last.span))
      end

      def parse_params
        @paren_depth += 1
        advance
        params = []
        unless peek.type == :rparen
          params << parse_param
          params << parse_param while accept?(:comma)
        end
        close = peek
        unless close.type == :rparen
          error("LUMA-P002", "expected ')' to close the parameters but found #{describe(close)}",
                close)
        end
        @paren_depth -= 1
        advance
        params
      end

      def parse_param
        name = expect(:identifier, "parameter name")
        expect(:colon, "':' and a parameter type")
        type = parse_type
        AST::Param.new(name: name.lexeme, type: type, span: join(name.span, type.span))
      end

      def parse_type
        name = expect(:identifier, "type name")
        return AST::TypeRef.new(name: name.lexeme, span: name.span) unless @tokens[@pos].type == :lbracket

        parse_type_arguments(name)
      end

      # `Array[Int]`・`Result[Int, String]` の `[` から `]` まで。型の位置の `[ ]` は添字ではなく型の構文(ADR 0016)。
      def parse_type_arguments(name)
        advance
        @paren_depth += 1
        args = [parse_type]
        args << parse_type while accept?(:comma)
        close = close_bracket("type arguments")
        AST::TypeRef.new(name: name.lexeme, args: args, span: join(name.span, close.span))
      end
    end
  end
end
