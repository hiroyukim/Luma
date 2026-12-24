# frozen_string_literal: true

module Luma
  # 設計書3.2節の文法に対する再帰下降Parser。入力はLexerのトークン列(EOF終端)。
  # NEWLINEの継続判定は文脈で行う: 括弧内と二項演算子直後の改行は読み飛ばす。
  class Parser
    ADDITIVE = { plus: AST::Add, minus: AST::Sub }.freeze
    MULTIPLICATIVE = { star: AST::Mul, slash: AST::Div, percent: AST::Rem }.freeze
    UNARY = { plus: AST::Pos, minus: AST::Neg }.freeze
    SEPARATORS = %i[newline semicolon].freeze

    def initialize(tokens)
      @tokens = tokens
      @pos = 0
      @paren_depth = 0
    end

    def parse
      skip_separators
      expr = parse_expression
      skip_separators
      token = peek
      error("LUMA-P003", "unexpected #{describe(token)} after expression", token) unless token.type == :eof
      AST::Program.new(expression: expr, span: expr.span)
    end

    private

    def parse_expression = parse_binary(ADDITIVE) { parse_term }

    def parse_term = parse_binary(MULTIPLICATIVE) { parse_unary }

    # 左結合: 左辺を畳み込みながら同じ優先順位の演算子を消費する。
    def parse_binary(operators)
      left = yield
      while (klass = operators[peek.type])
        advance
        skip_newlines # 二項演算子の直後の改行は継続
        right = yield
        left = klass.new(left: left, right: right, span: join(left.span, right.span))
      end
      left
    end

    def parse_unary
      token = peek
      klass = UNARY[token.type]
      return parse_primary unless klass

      advance
      operand = parse_unary
      klass.new(operand: operand, span: join(token.span, operand.span))
    end

    def parse_primary
      token = peek
      case token.type
      when :integer
        advance
        AST::Int.new(value: Integer(token.lexeme, 10), span: token.span)
      when :lparen then parse_group
      else error("LUMA-P001", "expected expression but found #{describe(token)}", token)
      end
    end

    def parse_group
      open = advance
      @paren_depth += 1
      expr = parse_expression
      close = peek
      error("LUMA-P002", "expected ')' to close '(' but found #{describe(close)}", close) unless close.type == :rparen
      @paren_depth -= 1
      advance
      # 括弧自体はノードにしないが、Spanは括弧を含める。
      rewrap(expr, join(open.span, close.span))
    end

    # 括弧内のNEWLINEは存在しないものとして扱う。
    def peek
      skip_newlines if @paren_depth.positive?
      @tokens[@pos]
    end

    def advance
      token = peek
      @pos += 1 unless token.type == :eof
      token
    end

    def skip_newlines
      @pos += 1 while @tokens[@pos].type == :newline
    end

    def skip_separators
      @pos += 1 while SEPARATORS.include?(@tokens[@pos].type)
    end

    def rewrap(node, span) = node.class.new(**node.to_h, span: span)

    def join(first, last)
      Span.new(source_id: first.source_id, start_byte: first.start_byte, end_byte: last.end_byte)
    end

    def describe(token)
      token.type == :eof ? "end of input" : "#{token.type} #{token.lexeme.inspect}"
    end

    def error(code, message, token)
      raise CompileError, Diagnostic.new(code: code, message: message, primary_span: token.span)
    end
  end
end
