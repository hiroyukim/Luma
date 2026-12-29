# frozen_string_literal: true

module Luma
  module Native
    # `luma native-asm` の表示(ADR 0121 観察手段)。MIR 命令(コメント行)→ x86-64 命令 → バイト列(16進)を、ファイル内の
    # オフセットとともに並べる。エンコーダが記録したデータから作るので、外部の逆アセンブラに依存しない。
    module Listing
      module_function

      def format(assembled)
        lines = ["; native-asm: x86-64 Linux, ELF64。左端はファイル内のオフセット(コードは #{ELF::CODE_OFFSET} 〜)"]
        assembled.entries.each { |entry| lines << line(entry) }
        "#{lines.join("\n")}\n"
      end

      def line(entry)
        case entry.kind
        when :comment then "; #{entry.text}"
        when :label then "#{entry.text}:"
        when :insn then instruction_line(entry)
        else data_line(entry)
        end
      end

      def instruction_line(entry) = "  #{offset(entry)}  #{hex(entry.bytes).ljust(30)}  #{entry.text}"

      # 文字列などの生データは、先頭の16バイトだけを16進で見せる(全体は ELF にある)。
      def data_line(entry)
        shown = hex(entry.bytes.byteslice(0, 16))
        "  #{offset(entry)}  #{(entry.bytes.bytesize > 16 ? "#{shown} ..." : shown).ljust(30)}  #{entry.text}"
      end

      def offset(entry) = ::Kernel.format("%04x", ELF::CODE_OFFSET + entry.offset)

      def hex(bytes) = bytes.unpack1("H*").scan(/../).join(" ")
    end
  end
end
