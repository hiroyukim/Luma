# frozen_string_literal: true

module Luma
  # 設計書3.2の字句規則。符号と整数は別トークン、NEWLINEは保持する。
  # 継続行の扱いはParser(M1)の責務なので、ここでは改行を消さない。
  class Lexer
    SYMBOLS = {
      "+" => :plus, "-" => :minus, "*" => :star, "/" => :slash, "%" => :percent,
      "(" => :lparen, ")" => :rparen, ";" => :semicolon, ":" => :colon, "," => :comma,
      "=" => :assign, "<" => :lt, ">" => :gt
    }.freeze

    # 2文字の記号。1文字より先に最長一致で試す。単独の `!` `&` `|` は未導入なのでL002になる。
    TWO_CHAR_SYMBOLS = {
      "==" => :eq, "!=" => :ne, "<=" => :le, ">=" => :ge, "&&" => :and_and, "||" => :or_or
    }.freeze

    # 予約語。識別子としては使えない(ADR 0008)。
    KEYWORDS = {
      "def" => :def, "if" => :if, "elsif" => :elsif, "else" => :else, "while" => :while,
      "end" => :end, "return" => :return, "true" => :true_literal, "false" => :false_literal
    }.freeze

    def initialize(source_file)
      @source = source_file
    end

    def tokens
      invalid_utf8! unless @source.valid_utf8?

      bytes = @source.text.b
      out = []
      pos = 0
      pos = scan_one(bytes, pos, out) while pos < bytes.bytesize
      out << make(:eof, pos, pos)
    end

    private

    def scan_one(bytes, pos, out)
      byte = bytes.getbyte(pos)
      case byte
      when 0x20, 0x09 then pos + 1
      when 0x0A then emit(out, :newline, pos, pos + 1)
      when 0x0D
        return emit(out, :newline, pos, pos + 2) if bytes.getbyte(pos + 1) == 0x0A

        unexpected!(pos) # 単独のCRは改行として扱わない
      when 0x23 then skip_comment(bytes, pos)
      when 0x30..0x39 then scan_integer(bytes, pos, out)
      when 0x41..0x5A, 0x61..0x7A, 0x5F then scan_identifier(bytes, pos, out)
      else scan_symbol(bytes, pos, out)
      end
    end

    def scan_symbol(bytes, pos, out)
      two = bytes.byteslice(pos, 2)
      return emit(out, TWO_CHAR_SYMBOLS[two], pos, pos + 2) if TWO_CHAR_SYMBOLS.key?(two)

      type = SYMBOLS[bytes.getbyte(pos).chr]
      unexpected!(pos) unless type
      emit(out, type, pos, pos + 1)
    end

    # 識別子は ASCII の [A-Za-z_][A-Za-z0-9_]*(設計書3.1)。キーワードは完全一致のときだけ。
    def scan_identifier(bytes, pos, out)
      stop = pos + 1
      stop += 1 while (b = bytes.getbyte(stop)) && identifier_byte?(b)
      word = bytes.byteslice(pos, stop - pos)
      emit(out, KEYWORDS.fetch(word, :identifier), pos, stop)
    end

    def identifier_byte?(byte)
      byte.between?(0x30, 0x39) || byte.between?(0x41, 0x5A) || byte.between?(0x61, 0x7A) || byte == 0x5F
    end

    # コメントは行末まで。改行自体は残す。CRLFのCRで止めて改行トークンにする。
    def skip_comment(bytes, pos)
      pos += 1
      while pos < bytes.bytesize
        byte = bytes.getbyte(pos)
        break if byte == 0x0A || (byte == 0x0D && bytes.getbyte(pos + 1) == 0x0A)

        pos += 1
      end
      pos
    end

    def scan_integer(bytes, pos, out)
      stop = pos
      stop += 1 while (b = bytes.getbyte(stop)) && b.between?(0x30, 0x39)
      emit(out, :integer, pos, stop)
    end

    def emit(out, type, start, stop)
      out << make(type, start, stop)
      stop
    end

    def make(type, start, stop)
      lexeme = @source.text.byteslice(start, stop - start)
      Token.new(type: type, lexeme: lexeme, span: Span.new(source_id: @source.id, start_byte: start, end_byte: stop))
    end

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
