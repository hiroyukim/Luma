# frozen_string_literal: true

module Luma
  class Parser
    # primary: リテラル・変数・呼出し・括弧・if式。
    module Primaries
      include Cursor

      STRING_ESCAPES = { "n" => "\n", "t" => "\t", "r" => "\r", '"' => '"', "\\" => "\\", "#" => "#" }.freeze

      private

      def parse_primary
        token = peek
        case token.type
        when :integer
          advance
          AST::Int.new(value: Integer(token.lexeme, 10), span: token.span)
        when :true_literal, :false_literal
          advance
          AST::Bool.new(value: token.type == :true_literal, span: token.span)
        when :string_begin then parse_string
        when :identifier then parse_name
        when :if then in_body { parse_if(advance) }
        when :lparen then parse_group
        when :lbracket then parse_array_literal
        when :case, :try then parse_case_or_try
        else error("LUMA-P001", "expected expression but found #{describe(token)}", token)
        end
      end

      def parse_case_or_try = peek.type == :try ? parse_try : in_body { parse_case(advance) }

      # `try(expr)`(ADR 0019)。括弧は必須。`?` を伝播演算子にはしない(設計書3.6)。
      def parse_try
        keyword = advance
        expect(:lparen, "'(' after 'try'")
        @paren_depth += 1
        operand = parse_expression
        close = close_paren("'try'")
        AST::Try.new(operand: operand, span: join(keyword.span, close.span))
      end

      # 文字列リテラル。補間のないものはStr、あるものはテキストと式の並びのInterp(ADR 0012)。
      def parse_string
        open = advance
        parts = []
        interpolated = false
        until peek.type == :string_end
          token = advance
          interpolated ||= token.type == :interp_begin
          parts << (token.type == :string_text ? decode_text(token) : parse_interpolation)
        end
        span = join(open.span, advance.span)
        return AST::Interp.new(parts: parts, span: span) if interpolated

        # 補間が無ければテキストは高々1個(Lexerが連続するテキストを1つにする)。
        AST::Str.new(value: (parts.first&.value || "").freeze, span: span)
      end

      def parse_interpolation
        expr = parse_expression
        expect(:interp_end, "'}' to close interpolation")
        expr
      end

      # Lexerが検証済みなので、未知のエスケープは来ない。
      def decode_text(token)
        value = token.lexeme.gsub(/\\(.)/m) { STRING_ESCAPES.fetch(Regexp.last_match(1)) }
        AST::Str.new(value: value.freeze, span: token.span)
      end

      # 識別子の直後の `(` は呼出し。括弧が無い識別子はローカル参照(設計書3.3)。
      def parse_name
        return parse_struct_new if struct_new_ahead?

        name = advance
        return AST::Var.new(name: name.lexeme, span: name.span) unless @tokens[@pos].type == :lparen

        advance
        @paren_depth += 1
        args = []
        unless peek.type == :rparen
          args << parse_expression
          args << parse_expression while accept?(:comma)
        end
        close = close_paren("call")
        block = parse_trailing_block
        AST::Call.new(name: name.lexeme, arguments: args, block: block, span: join(name.span, (block || close).span))
      end

      # `if`/`elsif` から `end` まで。elsifは else 側に入れた入れ子のIfとして表し、endは最も内側が消費する。
      def parse_if(keyword)
        condition = parse_expression
        require_separator("after the condition")
        then_branch = parse_body
        else_branch, last = parse_else(keyword)
        AST::If.new(condition: condition, then_branch: then_branch, else_branch: else_branch,
                    span: join(keyword.span, last.span))
      end

      def parse_else(keyword)
        case peek.type
        when :elsif
          nested = parse_if(advance)
          [AST::Block.new(statements: [nested], span: nested.span), nested]
        when :else
          advance
          branch = parse_body
          [branch, expect_end("'if'", keyword)]
        else [nil, expect_end("'if'", keyword)]
        end
      end

      def parse_group
        open = advance
        @paren_depth += 1
        return parse_unit(open) if peek.type == :rparen

        expr = parse_expression
        close = close_paren("'('")
        # 括弧自体はノードにしないが、Spanは括弧を含める。
        rewrap(expr, join(open.span, close.span))
      end

      # 式の位置の `()` はUnitリテラル(ADR 0008)。
      def parse_unit(open)
        close = advance
        @paren_depth -= 1
        AST::Unit.new(span: join(open.span, close.span))
      end
    end
  end
end
