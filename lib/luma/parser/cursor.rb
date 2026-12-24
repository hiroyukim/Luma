# frozen_string_literal: true

module Luma
  class Parser
    # トークン列の読み進めと診断。括弧内のNEWLINEは存在しないものとして扱う。
    module Cursor
      SEPARATORS = %i[newline semicolon].freeze
      BODY_END = %i[end else elsif in eof].freeze

      private

      def peek
        skip_newlines if @paren_depth.positive?
        @tokens[@pos]
      end

      def advance
        token = peek
        @pos += 1 unless token.type == :eof
        token
      end

      def accept?(type)
        return false unless peek.type == type

        advance
        true
      end

      def expect(type, what)
        token = peek
        error("LUMA-P005", "expected #{what} but found #{describe(token)}", token) unless token.type == type
        advance
      end

      # 開き括弧の後に増やした深さを戻し、閉じ括弧を消費して返す。
      def close_paren(what)
        close = peek
        message = "expected ')' to close #{what} but found #{describe(close)}"
        error("LUMA-P002", message, close) unless close.type == :rparen
        @paren_depth -= 1
        advance
        close
      end

      # `[` の後に増やした深さを戻し、閉じ括弧 `]` を消費して返す(ADR 0017)。
      def close_bracket(what)
        close = peek
        message = "expected ']' to close #{what} but found #{describe(close)}"
        error("LUMA-P002", message, close) unless close.type == :rbracket
        @paren_depth -= 1
        advance
        close
      end

      def expect_end(what, keyword)
        token = peek
        unless token.type == :end
          message = "expected 'end' to close #{what} at byte #{keyword.span.start_byte} but found #{describe(token)}"
          error("LUMA-P004", message, token)
        end
        advance
      end

      def require_separator(where)
        token = peek
        return if SEPARATORS.include?(token.type)

        error("LUMA-P005", "expected newline or ';' #{where} but found #{describe(token)}", token)
      end

      def require_separator_or_eof(where)
        require_separator(where) unless peek.type == :eof
      end

      # 本体の中では括弧による継続を解除し、改行を文区切りとして扱う。
      def in_body
        saved = @paren_depth
        @paren_depth = 0
        yield
      ensure
        @paren_depth = saved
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
end
