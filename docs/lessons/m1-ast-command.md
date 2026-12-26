# M1: `luma tokens` / `luma ast` で観察する

## 解く問題
字句列と構文木を、Rubyコードを書かずにコマンドから確認する。

## 実行例
```sh
ruby -Ilib bin/luma tokens examples/arithmetic.lm
ruby -Ilib bin/luma ast examples/arithmetic.lm
ruby -Ilib bin/luma ast --json examples/arithmetic.lm
ruby --disable-gems -Ilib bin/luma tokens examples/arithmetic.lm
```
`examples/arithmetic.lm` は `1 + 2 * 3`(コメント付き)。`ast` の期待出力:
```
Program(Add(Int(1), Mul(Int(2), Int(3))))
```
`*` が `+` より深い位置にあることが優先順位の結果。`--json` は各ノードが `type/span/line/column/children`(Intは `value` も)を持つ。形式は暫定(ADR 0007)。

## 対応するコード
- `Luma::CLI#run_ast`: ファイルを読み `SourceFile` にしてLexer、Parserへ渡す。
- `Luma::ASTPrinter`: ASTを表示用Hashへ変換する(ASTは変更しない)。

## 失敗例
`1 +` を渡すと stderr に `error[LUMA-P001]` が出て、stdoutは空、終了コードは2。

## 制約
式は一つのみ。JSON形式は暫定。次は `run` 以外の工程(IR等)の観察出力。

## 観察例: 境界つき型パラメータ(Issue #73、ADR 0085)
`def f[T: Shape](x: T): Int` の `ast --json` は、`Def` に `"bounds": {"T": "Shape"}` を持ち、子の先頭に境界の `TypeRef`(`Shape`、Span つき)が入る。境界のない `def f[T]` は、これまでと同じ出力(`bounds` は出ない)。`[T: A + B]` は `LUMA-P008`、`[T: ]` は `LUMA-P005`、型検査は Issue #74 で実装した([教材](m8-bounded-type-params.md))。
