# frozen_string_literal: true

module Luma
  class Lexer
    # 字句エラー(L001・L002・共通の診断作成)。Lexerが使う。
    module Errors
      private

      def unexpected!(pos)
        char = @source.text.byteslice(pos, 4).force_encoding(Encoding::UTF_8).scrub[0]
        width = char.bytesize
        raise_error("LUMA-L002", "unexpected character #{char.inspect}", pos, pos + width)
      end

      def invalid_utf8!
        bytes = @source.text.b
        pos = first_invalid_offset(bytes)
        raise_error("LUMA-L001", "invalid UTF-8 byte sequence", pos, pos + 1)
      end

      def first_invalid_offset(bytes)
        pos = 0
        while pos < bytes.bytesize
          char = bytes.byteslice(pos, 4).force_encoding(Encoding::UTF_8)
          char = char.chars.first
          return pos unless char&.valid_encoding?

          pos += char.bytesize
        end
        0
      end

      def raise_error(code, message, start, stop)
        span = Span.new(source_id: @source.id, start_byte: start, end_byte: stop)
        raise CompileError, Diagnostic.new(code: code, message: message, primary_span: span)
      end
    end
  end
end
