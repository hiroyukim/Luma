# ADR 0095: #76 の検証方針(差分入力・変異・examples と stdlib の扱い・所要時間)(Issue #76、暫定)

日付: 2026-12-27 / 状態: 承認済み(2026-12-27、luma-cycleが自動承認。ユーザー委任)。根拠: `docs/spec/self_hosting.md` 8節、ADR 0076・0088・0090・0093・0094、Issue #76、`docs/test-time.md`。

## 決定
1. **差分テスト**(`test/integration/sh3_collections_diff_test.rb`): `build` の `.lbc` のバイト列・診断(code・位置・文言)・終了コードを C0 と比べる。入力は、範囲内 `VALID`(文字列・補間・Bytes と組込み・配列・Map・組合せ・trap)、診断 `ERRORS`(C0 の規則から code を手で固定。T001〜T009・T012・T022・T024・T025・T044・T046・T069・L003・L004)、範囲外 `UNSUPPORTED`(「未対応」の表示が、最初の範囲外を指すこと)。`exec` の結果と trap(範囲外の添字・負の添字・`set` の範囲外・`bytes_get`・`bytes_slice` の範囲外・`bytes_from_array` の範囲違反)は、C0 の `exec` で C0 の `.lbc` と C1 の `.lbc` を動かして比べ、さらに、C1 の `.lbc` の `exec` と元のソースの `run` が(パスの表記を除いて)一致することも見る。
2. **`examples/` と `stdlib/`**: 範囲内の `strings`・`arrays`・`mir_array`・`mir_string` は C0 とバイト一致。残りの `examples/` と `stdlib/` 全件は、この単位の範囲外(`module`・`require`・`case`・`struct`・`enum` など)なので、C1 は「未対応」と表示して終了コード2(成功を装わない)ことを検査する。
3. **変異テスト**(`test/integration/sh3_collections_mutation_test.rb`、登録簿 `test/diff_sh3_collections_mutations.rb`): 型検査(配列・Map・補間・単相化・組込み)・組込みの表・定数表・コード生成・Serializer・範囲の検査・Resolver に誤りを入れ、全件が差分テストで検出されることを検査する。変異ごとに検出する入力を絞る(C1 を作り直す回数が多いので)。
4. **所要時間**: C1 のビルドは、テストクラスごとに作り直さず、同じプロセスで1回(`SH3Helpers.shared_c1_lbc`)。C0 の結果は `Runners.memoize` で共有し、C1 の実行は `H.compare` の並列(ADR 0090)を使う。計測値は報告と `docs/selfhost/status.md`・教材に書く。
5. **lib の補修(別 Issue 案)**: ADR 0090 の「`lib/luma/compiler.rb` が `TypedNode` を autoload せずに参照する」は、この単位でも `test/test_helper.rb` の先読みに頼っている。lib 側の直しは別 Issue。この単位では触らない。
