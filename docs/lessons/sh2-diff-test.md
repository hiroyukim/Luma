# SH2: C0/C1 差分テストの読み方

## 解く問題と理論用語
C1(Luma製コンパイラ)の正しさを、基準実装C0(Ruby製)との**差分テスト**で確かめる。同じ入力に同じコマンドを実行し、stdout・stderr・終了コードが一致するかを見る。一致だけでは、検査自体が壊れていても気づけない。そこで**変異テスト**で、わざとC1に誤りを入れ、差分テストが不一致を出すこと(= 検査が働くこと)を確かめる(`docs/spec/self_hosting.md` 8節、ADR 0076)。

## 小さい入力例と実行
```sh
ruby --disable-gems -Ilib -Itest test/diff_main.rb short   # 短縮コーパス(通常テストと同じ範囲)
bundle exec rake diff:full                                  # 完全版(時間がかかる。別タスク)
bundle exec rake diff:mutate                                # 変異テスト
```
出力の例(Issue #65 の後。Lexer は一致、Parser 未移植なので `ast` 系は未対応)。
```
差分テスト: 52件(一致 26、不一致 0、未対応 26、読込み失敗 0)
  [未対応] examples/arithmetic.lm ast (C1が未対応と表示)
```
終了コードは、**全件が一致のときだけ0**。

## 4種類の結果
| 表示 | 意味 | 合格か |
|---|---|---|
| 一致 | C0とC1で、stdout・stderr・終了コードが同じ | 合格に数える |
| 不一致 | どれかが違う。`違い: stdout, exit_code` のように、入力名と形態つきで出る | 不合格 |
| 未対応 | C1が「未対応」と表示した(C0は言っていない)。まだ移植していない機能 | 不合格(進み具合の数として見る) |
| 範囲外 | まだ移植していない構文を含む入力で、C1が「未対応」と明示し、stdout が空で終了コード非0(ADR 0083。Parser 後半(ADR 0084)で移植が揃ったので、今は該当する構文が無く、件数は0。仕組みは残してある) | 合格を妨げない(一致が1件以上あることも要る)。「未対応」と言いながら成功を装えば不一致 |
| 読込み失敗 | 入力を読めない、C1の `.lbc` を作れない等。比較できていない | 不合格 |

比較が0件でも合格にしない。「未対応」を成功にすると、何も移植していないのに緑になるので、数えるだけで合格にしない。

## 入力コーパス
`examples/` 全件、`test/` のLumaソース、固定seed 42 の生成入力、意図的な字句・構文エラー(UTF-8多バイト、CRLFを含む)。順序は固定。通常テスト(`test/integration/diff_short_cli_test.rb`)は短縮版。理由は、C1がRuby製VM上で動き、入力 × 4形態 × 2実装のプロセス起動が積み上がるため。

## 変異テストの手順
1. C1の `compiler/*.lm` のLexerまたはParserの一箇所を選び、`test/diff_lexer_mutations.rb` の `LIST`(`DiffHarness::Mutation::CATALOG` の元)に `{ name:, file:, from:, to: }` を足す。`from` は**そのファイル内で最初に現れる位置**が置換される。コメント内の同じ文字列に当たらないよう、前後の行を含めて一意にする。変異で無限ループにならないことを確かめる(ハーネスに時間切れは無い)。
(所要時間: 通常のテストの変異は、手がかりの入力 `test/diff_mutation_hints.rb` を先に比べ、検出できなければ全入力へ広げる。`rake diff:mutate` は手がかりを使わず全入力。ADR 0090、`docs/test-time.md`。)
2. `rake diff:mutate` は、元の `compiler/` を変えず、コピーに変異を入れて再ビルドし、変異用コーパス(`Corpus.mutation`: 短縮の examples と Lexer の各経路を通る境界入力)の `tokens`・`tokens --json` を比べる。基準が全件一致で、変異後に不一致が増えれば「検出」。C0 の結果は変異で変わらないので、`Runners.memoize` で使い回す。Parser(Issue #66)が入ったので、変異ごとに `Mutation#suite` を見る: Lexer の変異は4形態、Parser の変異(`parser.lm`・`ast.lm`・`ast_print.lm`)は `ast` 系の2形態(Parser の変異は `tokens` に出ない)で比べる。登録は `test/diff_parser_mutations.rb`。
3. 「未検出」の変異があれば、差分テストの入力が足りないか、その変異が**観察結果に出ない**(同値変異)。後者の例: L002 の Span の終端は診断の表示(開始位置だけ)に出ないので、幅だけの変異は検出できない。観察できる形(診断の文字が切れる)に変えた(ADR 0077 決定7)。
4. ソースが変わって `from` が見つからないと `Stale` で失敗する(黙って無変更にしない)。
5. 通常テストでは `test/integration/sh2_lexer_mutation_test.rb` が、登録した全変異について「検出」を確かめる(位置のずれ、トークン種別の取り違え、UTF-8の列計算の誤り、診断の位置、エスケープ、整数、出力の形)。

## 対応するコード
`test/diff_harness.rb`(`DiffHarness.compare`・`parallel_map`、`Corpus`、`Mutation`、`Runners`、`C1Build`)、`test/diff_lexer_inputs.rb`・`test/diff_lexer_mutations.rb`、`test/diff_main.rb`、`Rakefile`。ハーネス自身のテストは `test/unit/diff_harness_test.rb`(偽のコマンド出力)。

## 制約と次に進める点
- Lexer(Issue #65)・Parser(Issue #66 の前半・後半)は全入力で一致し(範囲外は0)、変異は全件(Lexer 12件、Parser 44件)検出される。C0 にだけある構文(#73 の型パラメータ境界など)が増えたら、`Corpus::OUT_OF_SCOPE` にその字句のパターンを足して「範囲外」と数えられる。
- `build`・`run` の比較、固定点(C2==C3)の検査、CIへの追加は、SH3の範囲。
