# frozen_string_literal: true

module Luma
  class Parser
    # 定義と文(def/代入/宣言/return/while)。本体は end/else/elsif/EOF で終わる。
    module Statements
      include Cursor

      private

      # 本体は end/else/elsif/EOF で終わる。終端トークン自体は消費しない。
      def parse_body
        statements = []
        skip_separators
        until BODY_END.include?(peek.type)
          statements << parse_statement
          token = peek
          unless SEPARATORS.include?(token.type) || BODY_END.include?(token.type)
            error("LUMA-P003", "unexpected #{describe(token)} after statement", token)
          end
          skip_separators
        end
        AST::Block.new(statements: statements, span: block_span(statements, peek))
      end

      def block_span(statements, terminator)
        if statements.empty?
          return Span.new(source_id: terminator.span.source_id, start_byte: terminator.span.start_byte,
                          end_byte: terminator.span.start_byte)
        end

        join(statements.first.span, statements.last.span)
      end

      def parse_statement
        token = peek
        case token.type
        when :return then parse_return
        when :while then parse_while
        when :defer then parse_defer
        when :def, :struct, :enum, :module then error("LUMA-P006", "'#{token.lexeme}' is only allowed at top level",
                                                      token)
        when :identifier then parse_identifier_statement
        else parse_expression
        end
      end

      def parse_identifier_statement
        case @tokens[@pos + 1].type
        when :colon then parse_declaration
        when :assign then parse_assignment
        else parse_expression
        end
      end

      def parse_declaration
        name = advance
        advance # ':'
        type = parse_type
        expect(:assign, "'=' and an initial value")
        skip_newlines
        value = parse_expression
        AST::Declare.new(name: name.lexeme, type: type, value: value, span: join(name.span, value.span))
      end

      def parse_assignment
        name = advance
        advance # '='
        skip_newlines
        value = parse_expression
        AST::Assign.new(name: name.lexeme, value: value, span: join(name.span, value.span))
      end

      def parse_return
        keyword = advance
        token = peek
        if SEPARATORS.include?(token.type) || BODY_END.include?(token.type)
          return AST::Return.new(value: nil,
                                 span: keyword.span)
        end

        value = parse_expression
        AST::Return.new(value: value, span: join(keyword.span, value.span))
      end

      # `defer do ... end`(ADR 0020)。`do` はdeferの直後だけに置ける(一般のdoブロックはM7)。
      def parse_defer
        keyword = advance
        expect(:do, "'do' after 'defer'")
        in_body do
          body = parse_body
          last = expect_end("'defer'", keyword)
          AST::Defer.new(body: body, span: join(keyword.span, last.span))
        end
      end

      def parse_while
        keyword = advance
        in_body do
          condition = parse_expression
          require_separator("after the while condition")
          body = parse_body
          last = expect_end("'while'", keyword)
          AST::While.new(condition: condition, body: body, span: join(keyword.span, last.span))
        end
      end
    end
  end
end
