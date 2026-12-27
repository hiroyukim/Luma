# frozen_string_literal: true

require "json"
require_relative "program"
require_relative "verifier"
require_relative "../span"
require_relative "../source"
require_relative "../diagnostic"
require_relative "../execution_result"
require_relative "serializer/encoder"
require_relative "serializer/decoder"

module Luma
  module Bytecode
    # JSON形式 `.lbc` の書出しと読込み(設計書5節末尾・M7、ADR 0015)。読込みは標準ライブラリの json だけを使い、書出しは
    # json gem の版で空の配列の書式が違わないよう自前の整形(Luma::JsonWriter、ADR 0091)を使う。
    # Rubyのオブジェクト直列化は使わない。読込みは常に Verifier を通し、通らなければCompileErrorで拒否する。
    # 形式の不正はLUMA-B001〜B004、意味の不正はVerifierのLUMA-V0xx。
    module Serializer
      FORMAT = "luma-bytecode"
      FORMAT_VERSION = 1
      MAX_NESTING = 16

      module_function

      # Programを.lbcのJSON文字列にする。sourceを渡すと本文とパスを埋め込み、execのtrap診断に行・列を付けられる。
      def dump(program, source: nil)
        document = {
          format: FORMAT, format_version: FORMAT_VERSION, top_locals: program.top_locals,
          constants: program.constants.map { |c| Encoder.constant(c) },
          **Encoder.type_tables(program),
          functions: program.functions.map { |f| Encoder.function(f) },
          instructions: program.instructions.each_with_index.map { |ins, i| Encoder.instruction(ins, program.spans[i]) }
        }
        document[:source] = { path: source.path, text: source.text } if source
        "#{JsonWriter.pretty(document)}\n"
      end

      # .lbcのJSON文字列を [Program, SourceFile または nil] にする。Verifier検査済み。
      def load(text)
        program, source = decode(text)
        Verifier.new.verify(program)
        [program, source]
      end

      # 形の検査だけ(Verifier前)。CLIが、埋め込みソースを使ってVerifierの診断に位置を付けるために使う。
      # 結果のProgramをそのまま実行しない。必ずVerifierを通す。
      def decode(text) = Decoder.new(text).decode
    end
  end
end
