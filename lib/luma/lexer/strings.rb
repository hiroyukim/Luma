# frozen_string_literal: true

module Luma
  class Lexer
    # 文字列リテラルと `#{expr}` 補間の字句(設計書3.6、ADR 0012)。文字列は入れ子になるので、
    # @modes(:code と :string の積)と @open(開き引用符の位置の積)で状態を持つ。Lexerが使う。
    module Strings
      # 文字列中のエスケープ(`\` の次のバイト)。`\#` は `#{` を補間にしないためのもの。
      ESCAPE_BYTES = "ntr\"\\#".bytes.freeze

      private

      def scan_newline(bytes, pos, out)
        return newline(out, pos, pos + 1) if bytes.getbyte(pos) == 0x0A
        return newline(out, pos, pos + 2) if bytes.getbyte(pos + 1) == 0x0A

        unexpected!(pos) # 単独のCRは改行として扱わない
      end

      # 補間の中の改行は許さない(文字列が閉じていない扱い)。
      def newline(out, start, stop)
        unterminated!(@open.last) if @modes.length > 1
        emit(out, :newline, start, stop)
      end

      def scan_quote_or_brace(byte, pos, out)
        byte == 0x22 ? open_string(out, pos) : close_interpolation(out, pos)
      end

      def open_string(out, pos)
        @modes.push(:string)
        @open.push(pos)
        emit(out, :string_begin, pos, pos + 1)
      end

      # `}` は補間の閉じのときだけ記号になる。それ以外は従来どおり未導入の文字(L002)。
      def close_interpolation(out, pos)
        unexpected!(pos) unless @modes.length > 1
        @modes.pop
        emit(out, :interp_end, pos, pos + 1)
      end

      # 文字列の中: 引用符で終わり、`#{` で補間に入り、それ以外は次の区切りまでを1つのテキストにする。
      # 生の改行は許さない(L003)。エスケープは検証だけして、復号はParserが行う。
      def scan_string_part(bytes, pos, out)
        byte = bytes.getbyte(pos)
        if byte == 0x22
          @modes.pop
          @open.pop
          return emit(out, :string_end, pos, pos + 1)
        end
        if byte == 0x23 && bytes.getbyte(pos + 1) == 0x7B
          @modes.push(:code)
          return emit(out, :interp_begin, pos, pos + 2)
        end

        emit(out, :string_text, pos, text_run_end(bytes, pos))
      end

      def text_run_end(bytes, pos)
        while pos < bytes.bytesize
          byte = bytes.getbyte(pos)
          break if byte == 0x22 || (byte == 0x23 && bytes.getbyte(pos + 1) == 0x7B)

          unterminated!(@open.last) if [0x0A, 0x0D].include?(byte)
          pos = byte == 0x5C ? check_escape(bytes, pos) : pos + 1
        end
        pos
      end

      # `\` の次が許されたエスケープなら2バイト進む。範囲は `\` と次の1文字(Unicodeスカラー値)。
      def check_escape(bytes, pos)
        unterminated!(@open.last) if pos + 1 >= bytes.bytesize
        return pos + 2 if ESCAPE_BYTES.include?(bytes.getbyte(pos + 1))

        width = @source.text.byteslice(pos + 1, 4).force_encoding(Encoding::UTF_8).chars.first.bytesize
        raise_error("LUMA-L004", "invalid escape sequence in string literal", pos, pos + 1 + width)
      end

      def unterminated!(start)
        raise_error("LUMA-L003", "unterminated string literal", start, start + 1)
      end
    end
  end
end
