# SH2: C0/C1 差分テストの読み方

## 解く問題と理論用語
C1(Luma製コンパイラ)の正しさを、基準実装C0(Ruby製)との**差分テスト**で確かめる。同じ入力に同じコマンドを実行し、stdout・stderr・終了コードが一致するかを見る。一致だけでは、検査自体が壊れていても気づけない。そこで**変異テスト**で、わざとC1に誤りを入れ、差分テストが不一致を出すこと(= 検査が働くこと)を確かめる(`docs/spec/self_hosting.md` 8節、ADR 0076)。

## 小さい入力例と実行
```sh
ruby --disable-gems -Ilib -Itest test/diff_main.rb short   # 短縮コーパス(通常テストと同じ範囲)
bundle exec rake diff:full                                  # 完全版(時間がかかる。別タスク)
bundle exec rake diff:mutate                                # 変異テスト
```
出力の例(C1がLexer・Parser未移植のとき)。
```
差分テスト: 52件(一致 0、不一致 0、未対応 52、読込み失敗 0)
  [未対応] examples/arithmetic.lm tokens (C1が未対応と表示)
```
終了コードは、**全件が一致のときだけ0**。

## 4種類の結果
| 表示 | 意味 | 合格か |
|---|---|---|
| 一致 | C0とC1で、stdout・stderr・終了コードが同じ | 合格に数える |
| 不一致 | どれかが違う。`違い: stdout, exit_code` のように、入力名と形態つきで出る | 不合格 |
| 未対応 | C1が「未対応」と表示した(C0は言っていない)。まだ移植していない機能 | 不合格(進み具合の数として見る) |
| 読込み失敗 | 入力を読めない、C1の `.lbc` を作れない等。比較できていない | 不合格 |

比較が0件でも合格にしない。「未対応」を成功にすると、何も移植していないのに緑になるので、数えるだけで合格にしない。

## 入力コーパス
`examples/` 全件、`test/` のLumaソース、固定seed 42 の生成入力、意図的な字句・構文エラー(UTF-8多バイト、CRLFを含む)。順序は固定。通常テスト(`test/integration/diff_short_cli_test.rb`)は短縮版。理由は、C1がRuby製VM上で動き、入力 × 4形態 × 2実装のプロセス起動が積み上がるため。

## 変異テストの手順
1. C1の `compiler/*.lm` のLexerまたはParserの一箇所を選び、`DiffHarness::Mutation::CATALOG` に `Mutation.new(name:, file:, from:, to:)` を足す(例: 比較演算子の字句の種別を取り違える)。`from` は**そのファイル内で最初に現れる位置**が置換される。コメント内の同じ文字列に当たらないよう、前後の行を含めて一意にする。
2. `rake diff:mutate` は、元の `compiler/` を変えず、コピーに変異を入れて再ビルドし、短縮コーパスを比べる。基準が全件一致で、変異後に不一致が増えれば「検出」。
3. 「未検出」の変異があれば、差分テストの入力が足りない。入力を足す。
4. ソースが変わって `from` が見つからないと `Stale` で失敗する(黙って無変更にしない)。

## 対応するコード
`test/diff_harness.rb`(`DiffHarness.compare`、`Corpus`、`Mutation`、`Runners`、`C1Build`)、`test/diff_main.rb`、`Rakefile`。ハーネス自身のテストは `test/unit/diff_harness_test.rb`(偽のコマンド出力)。

## 制約と次に進める点
- C1にLexer・Parserが入るまで、結果は全件「未対応」で、変異の登録簿は空(`rake diff:mutate` は成功しない)。入ったら、一致に変わることと、実変異が検出されることを確認する。
- `build`・`run` の比較、固定点(C2==C3)の検査、CIへの追加は、SH3の範囲。
