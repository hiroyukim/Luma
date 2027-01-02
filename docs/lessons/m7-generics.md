# M7: ジェネリックな関数と単相化

## 解決する問題と理論用語
同じ処理を型ごとに書き直したくない(`idInt`・`idBool`・`idString`...)。Luma は **型パラメータ**で、型だけが違う関数を1つの定義にまとめる。`def id[T](x: T): T` の `T` が型パラメータで、呼ぶ側が `id[Int](3)` と**型引数**を明示する(**型適用**)。仕様の根拠は設計書6節(235行)、ADR 0006 第3節、決めた細部は ADR 0022(暫定)。

- **単相化(monomorphization)**: ジェネリックな定義を、使われた型引数ごとの普通の関数にコピーして具体化する方式。`id[Int]` と `id[String]` は別々の関数になる。実行時には型引数もジェネリクスも残らない。対比は、1つの関数を型を消して共有する方式(型消去)で、Luma は採らない。
- **無制約の型パラメータ**: `T` には制約が無いので、`T` の値でできるのは代入・受け渡し・戻すことだけ。`x + 1` や `x == x` は書けない。
- **多相再帰**: 自分自身を別の型引数で呼ぶ再帰(`f[T]` の中の `f[Array[T]]`)。特殊化が無限に増えるので拒否する。
- **特殊化の爆発**: 型引数の組が増えるとコードが増える。そこで総数(256)と入れ子の深さ(8)に上限を置き、超えたら診断する。

## 小さい入力例と変換前後
```ruby
def id[T](x: T): T
  x
end

def main: Int
  id[Int](40) + bytesize(id[String]("hi"))   # 42
end
```
`luma ast` では `Call(id, Int, Int(40))` のように、型引数(TypeRef)が引数の前に並ぶ。`luma build` → `luma disasm` では、型引数ごとの関数が通常の関数として現れる(`examples/generics.lm` の出力から)。
```
function main(): Int [index=0 ...]
function id[Int](Int): Int [index=1 ...]
function id[String](String): String [index=2 ...]
function unwrap_or[Int](Option[Int], Int): Int [index=3 ...]
```
`main` の中の `id[Int](40)` は `CALL 1,1`、`id[String]("hi")` は `CALL 2,1`。VM は `id[Int]` がジェネリクス由来であることを知らない。

## 理論がどのクラス・メソッド・データ構造に対応するか
| 概念 | 場所 |
|---|---|
| 型パラメータ・型引数の構文 | `Parser::Definitions#parse_def`、`Parser::TypeApplications`(`f[Int](x)` の先読み)、`AST::Def#type_params`・`AST::Call#type_args` |
| 添字と型適用の区別 | Parserは `f[...](` だけを型適用にする。`f[Int]` だけの形は `TypeChecker::Arrays#reject_type_application_without_call`(T045) |
| 単相化(特殊化の生成) | `TypeChecker::Specialization#instantiate_function`(特殊化 `f[Int]` の名前・署名・検査待ち行列)、`#specialized_def`(具体的な型の注釈を持つ `Def` を作る) |
| 無制約の検査 | `TypeChecker::GenericFunctions#validate_generic_bodies`(型パラメータを不透明な型 `:T` にして本体を一度検査し、結果を捨てる) |
| 上限と多相再帰 | `Specialization::MAX_FUNCTION_INSTANCES`・`MAX_INSTANTIATION_DEPTH`、`#reject_polymorphic_self_call`(T022) |
| Option/Result との関係 | 型引数に `Option[Int]` を書ける。型の記号は `:"Option[Int]"`(ADR 0019、`Types.applied`)。列挙型のジェネリクスも同じ「型引数ごとに具体化」の考え方(`TypeChecker::Instantiation`) |

## 実行コマンドと期待結果
```sh
ruby -Ilib bin/luma run examples/generics.lm          # 42
ruby -Ilib bin/luma ast examples/generics.lm          # Call(id, Int, Int(40)) など
ruby -Ilib bin/luma build examples/generics.lm -o /tmp/g.lbc && ruby -Ilib bin/luma disasm /tmp/g.lbc
```

## 意図的な失敗例
| 入力 | 診断 |
|---|---|
| `id[Int](true)` | `LUMA-T001`(引数が型引数 `Int` と合わない。Spanは `true`) |
| `id(3)` | `LUMA-T024`(型引数は省略できない) |
| `id[Int, Bool](3)` | `LUMA-T024`(型引数の個数違い) |
| `id[Nope](1)` | `LUMA-T002`(未定義の型) |
| `f = id[Int]` | `LUMA-T045`(型適用は呼出しとして書く) |
| `def inc[T](x: T): T` の本体 `x + 1` | `LUMA-T001`(無制約の `T` に演算はできない。使われていなくても宣言の段階で拒否) |
| `def grow[T](x: T): Int` の本体 `grow[Array[T]]([x])` | `LUMA-T022`(多相再帰) |
| 型引数が257通り | `LUMA-T022`(特殊化の総数の上限256) |
| `def big[A, B, C, D, E](...)` | `LUMA-T023`(型パラメータは4個まで) |

## 実装の制約と次に発展させる点
- 型引数は推論しない(`id(3)` は書けない)。推論は単一化が必要で、研究候補(設計書235行)。
- ジェネリックな構造体 `struct Box[T]` は #92 で対応した([ADR 0130](../adr/0130-generic-structs.md)、[教材](m12-generic-structs.md))。型パラメータ制約(`T: Show`)、インターフェース、孤児規則は未実装(未決)。
- 検査は、型パラメータを具体的な型にして本体を検査し直すので、特殊化の数に比例して時間がかかる。上限(256・深さ8)の値は実測に基づいていない。
- コードサイズの上限は未設定(特殊化の総数だけ)。
