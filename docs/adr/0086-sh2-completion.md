# ADR 0086: SH2(フロントエンド)の完了判定の範囲と、Luma 自身のソースを差分テストへ入れる(Issue #67、暫定)

日付: 2026-12-27 / 状態: 承認済み(2026-12-27、luma-cycleが自動承認。ユーザー委任)。根拠: `docs/spec/self_hosting.md` 4節・7節 SH2・8節、Issue #67、ADR 0072〜0085。仕様(`docs/spec/`)は書き換えない。**判定とテスト基盤の決定のみ。Parser・Lexer の挙動は変えない。**

## 決めたこと(既存の ADR にない判断)
1. **SH2 完了の定義**: Lexer・Parser・AST・診断・Span の、C0 の文法の全体について、`tokens`・`tokens --json`・`ast`・`ast --json`・診断(code・位置・メッセージ)・終了コードが、`examples/` 全件・`test/` の `.lm` 全件・構文エラー入力・生成入力・境界入力で C0 と一致する。これを「サブセットではなく、C0 が読む文法の全部」と呼ぶ。ただし下の「既知の差」が残る。**SH2 が終わっても、Resolver 以降(SH3)は未移植で、全機能の自己コンパイルではない**(`status.md` に明記)。
2. **差分テストのコーパスへ Luma 自身のソースを足した**: `stdlib/*.lm`・`bench/**/*.lm` は通常テスト(`SH2CompletionTest`)で、`compiler/*.lm`(C1 自身。約4000行)は完全版(`rake diff:full`)だけ。理由: `compiler/parser.lm` 1ファイルで C1 の `ast` が約35秒、`ast --json` が約85秒かかり、通常テスト(約1100秒)を伸ばせないため(spec 8節「小さなコーパスの短縮版を通常テストに入れ、完全な版は別ジョブにする」)。
3. **既知の差(型パラメータ境界 `[T: Iface]`)は #67 の範囲外と判断**: #67 本文の受け入れ条件は「型パラメータ制約(#36・#37、未決)の構文は実装しない。C0 と合わせられない箇所は `needs-decision` として報告する」と書く。C0 は #73(ADR 0085)で境界を受理するようになり、C1 は P002 で拒否するので、この箇所は**合わせられていない**。C1 への移植は #73 本文・ADR 0085 が「別作業」とした。よって #67 では実装せず、(a) 差が残ることを `status.md`・教材・テスト(`test_known_gap_bounded_type_params_c0_accepts_c1_rejects`)に固定し、(b) #67 のコメントで報告する。`examples/` と差分テストの入力に境界つきの入力は無いので、条件1(全件一致)は満たす。移植するときは、この固定テストを一致の検査へ置き換える。
   - **追記(2026-12-27、Issue #83、ADR 0089)**: 境界の C1 への移植が済み、この既知の差は解消した。固定テストは一致の検査(`test_bounded_type_params_c0_and_c1_agree_no_known_gap`)に置き換えた。
4. **完了判定の検査をまとめた**: `test/integration/sh2_completion_test.rb`(Luma 自身のソースの一致、コーパスの網羅、完全版に `compiler/` が入ること、構文エラーの終了コード・ストリーム、既知の差、status.md・教材・この ADR の存在と内容、`--disable-gems` で後半の構文の `ast` が Ruby 製 Lexer・Parser・AST 等を読み込まないこと)。個々の構文の一致(`sh2_parser_corpus_test`)と変異テスト(`sh2_parser_mutation_test`、35件)は既存。

## 未決・制約(推測しない)
- 型パラメータ境界の C1 への移植(別 Issue)。複数境界の記法(ADR 0080 未決1)。
- 括弧・`if`・`case`・`do` の入れ子の深さは C1 が浅い(ADR 0083 決定8・ADR 0084)。差は `LUMA-R002`(終了コード非0)として見える。
- 未割当て符号位置(Cn)を含む文字列の `tokens` テキスト出力(Lexer の制約、ADR 0077)。
- `compiler/*.lm` は完全版でだけ検査する(通常テストでは検査しない)。

## 影響
- 追加: `docs/adr/0086-…`、`test/integration/sh2_completion_test.rb`、`docs/lessons/sh2-completion.md`。変更: `test/diff_harness.rb`(`Corpus.sh2_complete`・`self_sources`、`full` に自己ソース)、`docs/selfhost/status.md`、README。
