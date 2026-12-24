# ADR 0004: M3 Verifier・診断code・traceの暫定選択

日付: 2026-12-24 / 状態: 承認済み(ADR 0005、2026-12-24。#10の未決項目は除く)

## 決定
- `Bytecode::Verifier#verify(program)` は成功時に同じProgramを返し、失敗時は最初の違反を `CompileError`(Diagnostic)で中断する。設計書5節の「検証済みProgram / Diagnostic」に対応する。複数診断の収集は将来拡張。
- 検証違反のcodeは `LUMA-V0xx`(#6案の命名規則を延長した暫定値)。一覧は `docs/diagnostics.md`。
- primary_spanは違反した命令のSpan表(spans)の値。spans表の長さ不一致のみnil。
- VMは `run` の先頭で必ず検証する。不正バイトコードはtrapではなく `CompileError`(CLIでは終了コード2)。M2で `ArgumentError` だった経路は置き換えた(`ArgumentError` はVerifier通過後の内部不整合のみ)。
- 命令の形(オペランド有無・pop/push数)は `Verifier::SHAPES` の表に持つ。M4で命令を足すときに拡張する。VM側の `step` とは二重管理になるため、M4で統合を検討する。
- HALTは末尾に1つだけ許可し、HALT時のスタック高は1。HALT後の命令は `LUMA-V005`。
- trapの診断codeは変更しない(R001)。
- `luma run --trace` は命令ごとに `0003 MUL        => [1, 6]`(命令番号、命令、実行後の値スタック)をstderrへ出す。trapは `trap <code>: <message>`。HALTは行を出さない。書式は暫定で、stdout・終了コードはtraceの有無で変わらない。
- 範囲外: 分岐合流の高さ・型、ローカル初期化(M4)。
