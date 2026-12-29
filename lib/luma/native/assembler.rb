# frozen_string_literal: true

require_relative "instructions"

module Luma
  module Native
    # x86-64 の命令エンコーダ(ADR 0121 N1-0)。必要な命令だけを、Intel SDM の符号化規則どおりに機械語へ変える。
    # 分岐の行き先はラベルで書き、`assemble` で rel32(次の命令の先頭からの相対)に解決する。rel32 だけを使うので、
    # 命令の長さは行き先に依らず、1回の走査で配置が決まる(決定的)。各命令は、アセンブリ風の文字列・オフセット・バイト列を
    # 記録し、`luma native-asm` の表示に使う(外部の逆アセンブラに頼らない)。
    class Assembler
      include Instructions

      # 記録する1行。kind は :insn(命令)・:label・:comment・:data。offset はコード先頭からのバイト位置。
      Entry = Struct.new(:kind, :text, :offset, :bytes)
      # 解決済みのコード。entries(表示用)と bytes(連結した機械語)。
      Assembled = Data.define(:bytes, :entries, :labels)

      def initialize
        @entries = []
        @labels = {}
        @fixups = [] # [entry, ラベル名]。rel32 は命令の末尾の4バイト。
        @size = 0
      end

      def comment(text) = @entries << Entry.new(:comment, text, @size, "".b)

      def label(name)
        raise ArgumentError, "duplicate label: #{name}" if @labels.key?(name)

        @labels[name] = @size
        @entries << Entry.new(:label, name.to_s, @size, "".b)
      end

      # ラベル付きの生データ(文字列など)。命令ではないので、コードの後ろへまとめて置く。
      def data(name, bytes)
        label(name)
        entry = Entry.new(:data, "db #{bytes.bytes.length} bytes", @size, bytes.b)
        @size += bytes.bytesize
        @entries << entry
      end

      # ラベルを解決して、機械語を確定する。
      def assemble
        @fixups.each do |entry, target|
          dest = @labels.fetch(target) { raise ArgumentError, "undefined label: #{target}" }
          rel = dest - (entry.offset + entry.bytes.bytesize)
          entry.bytes = entry.bytes.byteslice(0, entry.bytes.bytesize - 4) + [rel].pack("l<")
        end
        Assembled.new(bytes: @entries.map(&:bytes).join.b.freeze, entries: @entries.freeze, labels: @labels.freeze)
      end

      private

      # 引数の並び(整数・整数の配列・文字列)を1つのバイト列にして、1行の命令として記録する。
      def insn(text, *parts, label: nil)
        bytes = parts.flatten.map { |part| part.is_a?(String) ? part.b : [part].pack("C") }.join.b
        entry = Entry.new(:insn, text, @size, bytes)
        @fixups << [entry, label] if label
        @size += bytes.bytesize
        @entries << entry
      end
    end
  end
end
