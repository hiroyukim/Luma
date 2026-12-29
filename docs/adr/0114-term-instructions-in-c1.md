# ADR 0114: 端末制御の3命令を C1 にも入れる(Issue #102、暫定)

日付: 2026-12-29 / 状態: **承認済み(2026-12-29、luma-cycleが自動承認。ユーザー委任。全テスト4553 runs 0 failures、RuboCop、性能比1.03/1.01を確認。Issue #102 の実装担当の判断。後から覆せる)**。根拠: ADR 0113(`TERM_RAW`・`TERM_SIZE`・`POLL` の追加)、ADR 0108(C1 の Verifier は C0 の命令表と一致させる。命令の表の名前は C0 の `Verifier::Structure::SHAPES` と同じ)、ADR 0104(C1 の `host_*` 8個、名前・型・命令は C0 と同じ)、`docs/spec/self_hosting.md` 4節・8節。

## 決定
C0 の Verifier に命令を3つ足したので、C1 の Verifier(`compiler/verify_ops.lm`)も同じ3つを持つ。これをしないと、C1 の `verify` が C0 の `.lbc` を `LUMA-V001`(未知の命令)で拒否し、差分テスト(命令の網羅、`test_opcode_names_in_c1_match_c0_shapes`)が壊れる。あわせて C1 の組込みの表(`compiler/symbols.lm`)にも3つの `host_*` を足し、C1 の `build` が C0 とバイト一致する `.lbc` を出す範囲に入れる(ADR 0104 の `host_*` 8個の延長)。

| 項目 | C0 | C1 |
|---|---|---|
| 命令の型規則 | `FdEffects::FD_SHAPES`(`TERM_RAW: Int Int → Int`、`TERM_SIZE: Int → Int`、`POLL: Int Int → Int`) | `verify_ops.lm`(`VxFixed(types2("Int", "Int"), "Int", true)` など。先にスタックの深さを見る流儀は `FD_*` と同じ) |
| 構造(オペランドなし) | `Structure::SHAPES` | 同じ規則(`VxFixed` はオペランドを持たない) |
| 組込みの署名・命令 | `Builtins::FUNCTIONS` | `symbols.lm`(`builtin_names`・`supported_builtins`・`term_sig`・`host_opcode`) |

- 命令は計 69 個になった(ADR 0108 の「命令66個」+3)。ADR 0108 とその教材・status の「66個」は、その時点の数のまま残す(履歴)。
- 差分テストの入力に、3命令の ok・V003・V012 の手書き `.lbc`(`diff_sh3_verify_full_inputs.rb` の `SIMPLE` 表から自動で作る)と、3つの組込みの C0/C1 バイト一致の入力と診断(T001・T005・T007・T009)を足した。変異(`diff_sh3_host_mutations.rb`)も足した。既存の変異の `from` は、周囲の文字列を足して、一意のまま保った。
- C1 の挙動の差は無い(「未対応」の経路は増やさない)。

## 制約
C1 は Verifier とコンパイラ側だけ。C1 の VM・Host は存在しない(実行は C0 の VM が行う)ので、C1 製の `Host::Terminal` は無い。
