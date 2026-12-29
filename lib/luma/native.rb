# frozen_string_literal: true

require_relative "native/assembler"
require_relative "native/elf"
require_relative "native/codegen"
require_relative "native/compiler"

module Luma
  # ネイティブバックエンド(Issue #108、ADR 0121 N1-0、ADR 0122)。Verifier 通過後の MIR(最適化前)から、x86-64 Linux の
  # 静的 ELF64 実行ファイルを直接書き出す。自前の命令エンコーダ(Assembler)と自前の ELF 書出し(ELF)だけを使い、
  # 外部のアセンブラ・リンカ・libc・LLVM・FFI は使わない(CLAUDE.md 1節、ADR 0121 の解釈 A)。
  module Native
    # 範囲外の入力。`native: 未対応: <理由>` を stderr に出して終了コード2にする(常に成功するスタブにしない)。
    class Unsupported < StandardError; end
  end
end
