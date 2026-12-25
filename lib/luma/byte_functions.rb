# frozen_string_literal: true

module Luma
  module Builtins
    # Bytes と String の組込み5つ(ADR 0057 決定1、ADR 0062)。参照評価器とVMが同じ実装を使い、値とtrapの一致を保つ。
    # Bytesは不変なので、slice・concat・from_array は新しいBINARY文字列(コピー)を返す。範囲の規則はここだけに置く。
    # 位置と長さはInt(任意精度)で来るので、`start + len` の溢れは起きない(Rubyの整数は桁あふれしない)。
    module ByteFunctions
      OPCODES = %i[BYTES_GET BYTES_SLICE BYTES_CONCAT BYTES_FROM_ARRAY STR_FROM_BYTES].freeze

      module_function

      # args は評価済みの引数(Bytes は BINARY の文字列、Array[Int] は Ruby の配列)。spanはtrapの位置(呼出し式)。
      # STR_FROM_BYTES は正しければ UTF-8 の String、そうでなければ nil(呼出し側が Some/None にする)。
      def apply(opcode, args, span)
        case opcode
        when :BYTES_GET then get(*args, span)
        when :BYTES_SLICE then slice(*args, span)
        when :BYTES_CONCAT then args.first.b + args.last.b
        when :BYTES_FROM_ARRAY then from_array(args.first, span)
        when :STR_FROM_BYTES then utf8(args.first)
        else raise ArgumentError, "unknown bytes opcode: #{opcode}"
        end.then { |result| result&.freeze }
      end

      def get(bytes, position, span)
        unless position.between?(0, bytes.bytesize - 1)
          raise Trap.bytes_out_of_range(span, "bytes_get position #{position} is out of range " \
                                              "(length #{bytes.bytesize})")
        end

        bytes.getbyte(position)
      end

      def slice(bytes, start, length, span)
        unless start >= 0 && length >= 0 && start + length <= bytes.bytesize
          raise Trap.bytes_out_of_range(span, "bytes_slice start #{start} length #{length} is out of range " \
                                              "(length #{bytes.bytesize})")
        end

        bytes.byteslice(start, length).b
      end

      def from_array(values, span)
        bad = values.grep_v(0..255).first
        raise Trap.byte_value_out_of_range(span, bad) if bad

        values.pack("C*")
      end

      # UTF-8として正しいときだけ文字列にする。Rubyの検査は、過長な符号・サロゲート(U+D800〜DFFF)・U+10FFFF超・
      # 途中で切れた列・孤立した継続バイトをすべて不正とする(ADR 0057)。
      def utf8(bytes)
        text = bytes.dup.force_encoding(Encoding::UTF_8)
        text.valid_encoding? ? text : nil
      end
    end
  end
end
