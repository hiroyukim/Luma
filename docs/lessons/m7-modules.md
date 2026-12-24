# M7: module と名前解決

## 解決する問題と理論用語
関数が増えると、同じ名前(`square` など)がぶつかる。**名前空間(namespace)**で関数をグループにまとめ、`Geometry::square(x)` のように**修飾名(qualified name)**で呼ぶ。名前から宣言を決める工程が**名前解決(name resolution)**で、Luma ではこれを型検査より前の独立した工程にする。仕様の根拠は設計書3.6節(`module App` / 定義 / `end`、`App::name(...)`)、決めた細部は ADR 0023(暫定)。

## 小さい入力例と変換前後
```ruby
module Geometry
  def square(x: Int): Int
    x * x
  end
  def hyp2(a: Int, b: Int): Int
    square(a) + square(b)      # 同じモジュールの square
  end
end
def square(x: Int): Int       # トップレベルの square は別の関数
  x + 1000
end
def main: Int
  Geometry::hyp2(3, 4) + square(1)   # 25 + 1001 = 1026
end
```
`luma tokens` では `module` が `MODULE`、`::` が `COLON_COLON`(1つのトークン)になる。`luma ast` では次のようにモジュールが `Module(名前, [関数...])`、修飾名の呼出しが名前に `::` を含む `Call` になる。
```
Module(Geometry, [Def(square, ...), Def(hyp2, ..., Call(square, Var(a)) ...)])
Call(Geometry::hyp2, Int(3), Int(4))
```
名前解決のあと(型検査・VMが見る形)は、モジュールが消えて、関数が `Geometry::square`・`Geometry::hyp2`・`square`・`main` という名前の関数の並びになる。`hyp2` の中の `square(a)` は `Call(Geometry::square, ...)` に書き換わる。`luma build` → `luma disasm` では `function Geometry::square(Int): Int` のように、解決済みの名前で現れる。

## 理論がどのクラス・メソッド・データ構造に対応するか
| 理論 | 実装 |
|---|---|
| 字句 | `Lexer` の `TWO_CHAR_SYMBOLS` の `::`、`KEYWORDS` の `module` |
| 構文 | `Parser::Modules#parse_module`(宣言)、`#parse_qualified_call`(修飾名) |
| 抽象構文 | `AST::ModuleDef`、修飾名は `AST::Call#name`(`"Geometry::square"`) |
| 名前解決 | `Luma::Resolver`: モジュール表 `{モジュール名 => {関数名 => Def}}` を集め(`collect`)、木を歩いて呼出しを書き換える(`rewrite`) |
| 平坦化(flattening) | モジュールの関数を `名前::関数名` のトップレベルの関数にする。以降の工程はモジュールを知らない |
| 診断 | T046(未定義のモジュール)、T047(モジュールに無い関数)、T005(宣言の衝突) |

解決の規則は、(1) 修飾名はモジュールの表で引く、(2) モジュールの中の修飾なしの名前は、まず同じモジュール、無ければトップレベル・組込み、(3) モジュールの外の修飾なしの名前はモジュールを見ない、(4) 仮引数と同名の呼出し(`block(x)`)はローカルが優先、の4つ。

## 実行コマンド、期待結果、意図的な失敗例
```sh
ruby -Ilib bin/luma tokens examples/modules.lm   # MODULE / COLON_COLON が現れる
ruby -Ilib bin/luma ast examples/modules.lm      # Module(...) と Call(Geometry::square, ...)
ruby -Ilib bin/luma run examples/modules.lm      # 1034
```
意図的な失敗(`main` の中に書いて `run`):
- `Nope::f(1)` → `error[LUMA-T046]: undefined module 'Nope'`(Spanは `Nope`)
- `Geometry::cube(1)` → `error[LUMA-T047]: module 'Geometry' has no function 'cube'`(Spanは `Geometry::cube`)
- `hyp2(1, 2)`(モジュールの外で修飾なし) → `error[LUMA-T002]: undefined function 'hyp2'`
- `Geometry :: square(3)`(`::` の前後に空白) → `error[LUMA-P005]`
終了コードはいずれも2、診断はstderr。

## 実装の制約と、次に発展させる点
- 名前空間は1段で、モジュールに入れられるのは関数だけ。型の修飾名(`App::Point`)・入れ子のモジュール・`private`・`use` は未対応(ADR 0023の未決)。
- `require`(静的読込み)と複数ファイルは #20 以降。モジュールとファイルの対応はそこで決める。
- 参照評価器も同じ `Resolver` を通すので、評価器とVMで名前の解決が食い違うことはない。解決そのものの正しさは、評価器とVMの差分と、診断のテストで確かめる。
