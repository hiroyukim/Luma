# 教材: SH2 完了報告(フロントエンドのLuma化、Issue #67、ADR 0086)

## 解決する問題と理論用語
セルフホストの第2段階 SH2 は、**フロントエンド**(Lexer・Parser・AST・診断・Span)をLumaで書き直し、Ruby製のC0と**観察結果が一致する**ことを確かめる段階(`docs/spec/self_hosting.md` 7節)。「一致」は、`tokens`・`tokens --json`・`ast`・`ast --json` の stdout、診断の stderr(code・位置・メッセージ)、終了コードがバイト単位で同じことを指す(差分テスト、differential testing)。一致は正しさの証明ではないので、**変異テスト**(わざとC1を壊して、差分テストが落ちるか)を併せて行う。ここでは、SH2 を「完了」と呼べる範囲と、呼べない範囲(**サブセットと全機能の区別**)を報告する。

## 小さい入力例と変換前後
```
def f(a: Int): Int
  a + 2 * 3
end
```
C0(`ruby -Ilib bin/luma ast in.lm`)と C1(`luma exec c1.lbc -- ast in.lm`)が、同じ1行の木を出す。
```
Program(Def(f, [Param(a, Int)], Int, Block(Add(Var(a), Mul(Int(2), Int(3))))))
```
構文エラー(`1 < 2 < 3`)も、同じ診断 `in.lm:1:7: error[LUMA-P007]: comparison operators do not chain; add parentheses` と終了コード2になる。

## どのクラス・メソッド・データ構造に対応するか
| 完了判定の部品 | 場所 |
|---|---|
| 差分テストのコーパス(examples・test・stdlib・bench・境界入力・構文エラー入力・生成入力) | `test/diff_harness.rb`(`Corpus`・`SelfSources`)、`test/diff_parser_inputs.rb` |
| 完全版だけに入る C1 自身のソース `compiler/*.lm` | `SelfSources::FULL`(`rake diff:full`) |
| 変異テスト(Lexer 12件・Parser 44件) | `test/diff_*_mutations.rb`、`rake diff:mutate` |
| 完了判定の検査 | `test/integration/sh2_completion_test.rb`・`sh2_completion_docs_test.rb` |
| Ruby製コンパイラ部品を読み込まない検査 | `$LOADED_FEATURES` を別プロセスで調べる(`sh2_completion_test.rb`ほか) |

## SH2 で完了したこと(サブセットではなく C0 の文法の全体)
- Lexer(`tokens`)、Parser・AST(`ast`)、診断(L001〜L004・P001〜P007)、Span(UTF-8バイト位置・行列)。式・文・`def`・型注釈・配列・呼出し・型適用・メソッド・`try`・文字列補間と、`struct`・`enum`・`case/in`・`module`・`require`・`interface`・`impl`・`defer`・`do` ブロック・`A::b`・`Name.new(...)`。
- 全入力で一致: `examples/` 全件、`test/` の `.lm`、`stdlib/`・`bench/` の `.lm`、構文エラー入力、生成入力(固定seed 42)、境界入力(UTF-8・CRLF・不正UTF-8・巨大整数ほか)。完全版(`rake diff:full`)は `compiler/*.lm`(C1 自身)を含めて **1296件が全件一致**(不一致・未対応・読込み失敗・範囲外は0)。
- 変異テスト: Lexer 12件・Parser 44件を、全件、差分テストが検出する。
- `ruby --disable-gems` で動き、C1 の `ast` は Ruby 製の Lexer・Parser・AST・JsonWriter 等を1つも読み込まない(`examples/{enums,structs,blocks,modules}.lm` で検査)。

## 未移植と、サブセット/全機能の区別
- **C1 は `tokens` と `ast` だけ**。Resolver・Loader・TypeChecker・Compiler・Verifier・Serializer(SH3)、HIR/MIR/SSA/最適化/e-graph(SH4)は**未移植**で、C0→C1→C2→C3 の固定点も未実施。SH2 の完了は、全機能の自己コンパイルではない(`docs/selfhost/status.md`)。
- **残る差(隠さない)**:
  1. 型パラメータ境界 `[T: Iface]`(#73、ADR 0085): **解消した**(Issue #83、ADR 0089)。C1 の Parser も受理し、`ast`・`ast --json`・診断(P008・P009・P002)が C0 と一致する。`test_bounded_type_params_c0_and_c1_agree_no_known_gap` と `sh2_parser_bounds_test.rb` が検査する。C1 の型検査・単相化の境界は SH3(#79)。
  2. 入れ子の深さ: 括弧 約81段・`if` 65段・`case` 61段・`do` ブロック 54段まで(VM の呼出し深さ 1000)。超えると `LUMA-R002`(終了コード非0)。C0 はもっと深い。
  3. 未割当て符号位置(Cn)を含む文字列の `tokens` テキスト出力(ADR 0077)。
  4. 構造体の `with`(ADR 0079)は C0 の文法にも無い。

## 実行コマンドと期待結果・計測した実行時間
```sh
ruby --disable-gems -Ilib bin/luma build compiler/main.lm -o /tmp/c1.lbc
ruby --disable-gems -Ilib bin/luma exec /tmp/c1.lbc -- ast examples/enums.lm --json   # C0 と同じ出力
bundle exec ruby -Ilib:test test/integration/sh2_completion_test.rb                   # 完了判定
bundle exec rake diff:full                                                            # 完全版(別タスク)
bundle exec rake diff:mutate                                                          # 変異テスト
```
計測(Ruby 製VM上で C1 を動かす。C0 の数ミリ秒〜数秒に対し、C1 は大きく遅い。高速化は主張しない。実行時間は同じ機械での1回の実測):
- `compiler/parser.lm`(約1500行)の `ast`: 約35秒、`ast --json`: 約85秒(C1)。`stdlib/io.lm`: 0.9秒 / 1.5秒。`bench/workloads/fib.lm`: 0.5秒 / 0.6秒。
- 完全版 `rake diff:full`(1296件・4形態、C0 と C1 の両方): 約720秒(12分、他の処理と並行)。
- 通常テストへ足した分(`SH2CompletionTest` 6件。test・stdlib・bench の `.lm` と、後半の構文の `--disable-gems` 検査): 約30秒(並列実行、単独)。全テスト(約1100秒)への加算は、他のテストと並列に走るため数%以内。

## 意図的な失敗例
| 入力 | 結果 |
|---|---|
| `def f[T: Shape](x: T): Int\n  1\nend` | C0 は成功(終了コード0)、C1 は `LUMA-P002`(終了コード2)。既知の差 |
| `struct P\n  x: Int\nend\ndef f: Int\n  case 1\n  in\nend` | C0・C1 とも同じ診断(`LUMA-P…`)と終了コード2、stdout は空 |
| 括弧を90段以上 | C1 は `LUMA-R002`(trap、終了コード非0)。C0 は成功 |

## 実装の制約と、次に発展させる点
- 次は SH3: Resolver・型検査・コード生成・Verifier・`.lbc` 書出しのサブセット。そのために、(型パラメータ境界の Parser への移植は Issue #83 で済んだ。)**入れ子の深さの差**(VM の呼出し深さに依存しない反復的な実装、または上限の引上げ)を検討する。
- `compiler/*.lm` の一致は完全版だけ。通常テストに入れるなら、`ast` の速度(C1 の VM 上の実行時間)の改善が先。
