# ADR 0003: M2 参照評価器・コンパイラ・VMの暫定選択

日付: 2026-12-24 / 状態: 承認済み(ADR 0005、2026-12-24)

## 決定
- 実行時trapの診断codeは `LUMA-R001`(ゼロ除算。`/` と `%` の両方)。#6の案「Rxxx=実行時trap」に沿う暫定値。
- trapのprimary_spanは、除算・剰余の式ノード全体(`a / b` の範囲)。参照評価器とVMは同じSpanを報告する。
- 単項 `+` は命令を出さない(値を変えないため)。ASTには `Pos` として残る。
- `luma run` は値をstdoutへ整数1行で出力する。trapはstderrへ診断、終了コード1。コンパイル不正は2。
- 除算・剰余は `Luma::IntMath` に集約し、評価器とVMが共有する(0方向への切り捨て、`a == (a/b)*b + a%b`)。
- 実行結果は `ExecutionResult`(値/trap/スタック履歴)。trap(利用者プログラムの失敗)、`CompileError`、Rubyの例外(実装バグ・不正バイトコード)を区別する。
- Verifier・`--trace` はM3。M2のVMは検証なしで、不正バイトコードはArgumentErrorになる。

Issue #6 で別の決定が出た場合は、codeや表示を置き換える。
