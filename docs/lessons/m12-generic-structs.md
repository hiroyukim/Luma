# M12: ジェネリックな構造体 `struct Name[T]`

## 解決する問題と理論用語
`Stack[T]`(undo 用)のような「中身の型だけが違う入れ物」を、型ごとに `struct IntStack`・`struct StringStack` と書き直したくない。Luma は列挙型 `enum Option[T]`(M6)、ジェネリックな関数 `def id[T]`(M7)に続いて、構造体にも **型パラメータ**を持たせる。実装の方式は同じ **単相化**で、`Pair[Int, String]` が現れた時点で、`first: Int`・`second: String` の**具体的な構造体**を1つ作る。実行時にはジェネリクスは残らない。決めた細部は [ADR 0130](../adr/0130-generic-structs.md)(暫定)。

- **雛形(テンプレート)**: 型パラメータを含んだままの宣言。使われなくても、フィールドの型名は検査する(未定義の型は `LUMA-T002`)。
- **具体化(インスタンス)**: 雛形に型引数を与えた構造体。名前は型の記号と同じ `Pair[Int,String]`(カンマの後に空白なし)。同じ型引数は1つを共有する。
- **型引数は明示**: 生成は `Pair[Int, String].new(first: 1, second: "a")`。`Pair.new(...)` から型を推論することはしない(推論は単一化が必要で、ジェネリックな関数でも明示にした)。

## 小さい入力例と変換前後
```ruby
struct Pair[A, B]
  first: A
  second: B
end

def swap[A, B](p: Pair[A, B]): Pair[B, A]
  Pair[B, A].new(first: p.second, second: p.first)
end

def main: Int
  s = swap[Int, String](Pair[Int, String].new(first: 7, second: "abc"))
  bytesize(s.first) * 10 + s.second   # 37
end
```
`luma build` → `luma disasm` の構造体表には、使われた具体化だけが、通常の構造体として並ぶ(`swap[Int,String]` の呼出しで `Pair[Int,String]` と `Pair[String,Int]` の2つ)。雛形 `Pair[A,B]` 自体は表に載らない。VM・Verifier・`.lbc` は、ジェネリクス由来であることを知らない(`format_version` も 1 のまま)。

`luma ast` では、宣言に `"params": ["A", "B"]` が、生成式に型引数(TypeRef)が子として現れる。ジェネリックでない構造体の出力は変わらない。

## 理論がどのクラス・メソッド・データ構造に対応するか
| 理論 | 実装 |
|---|---|
| 宣言・生成の構文 | `lib/luma/parser/structs.rb`(`parse_struct`・`struct_new_ahead?`)、`AST::StructDef#params`・`AST::StructNew#type_args` |
| 雛形と単相化 | `lib/luma/typecheck/generic_structs.rb`(`StructTemplate`・`instantiate_struct`)。列挙型の `Generics`・`Instantiation` と同じ上限(T022)を共有 |
| 具体的な構造体の表 | `TypeChecker#struct_table` → `TypedNode#structs`。Compiler(構造体表)と HIR(型表)はこの表から作る |
| 実行時の値 | 具体名 `Pair[Int,String]` のヒープの構造体。結果にするとき `[...]` 以降を落として `Pair(1, 2)` と表示(参照評価器は雛形名) |

## 実行コマンドと期待結果
```sh
ruby -Ilib bin/luma run  g.lm                      # 37
ruby -Ilib bin/luma run  g.lm --via opt            # 37(mir・ssa も同じ)
ruby -Ilib bin/luma run  g.lm --gc-stress          # 37
ruby -Ilib bin/luma build g.lm -o g.lbc && ruby -Ilib bin/luma exec g.lbc   # 37
```

## 意図的な失敗例
| 入力 | 診断 |
|---|---|
| `Pair[Int].new(first: 1, second: 2)`(型引数の個数違い) | `LUMA-T024`(Span は式全体) |
| `p: Pair = ...`、`Pair.new(...)`(型引数なし) | `LUMA-T024` |
| `User[Int]`(ジェネリックでない構造体に型引数) | `LUMA-T024` |
| `Pair[Int, String].new(first: 1, second: 2)` | `LUMA-T001`(`second` は `String`) |
| `Pair[Int, Nope].new(...)` | `LUMA-T002` |
| `struct Grow[T]` が `Grow[Array[T]]` を含む(多相再帰) | `LUMA-T022`(具体化の上限128) |

## 実装の制約と次に発展させる点
- 型パラメータ境界つきの構造体(`struct Box[T: Iface]`)、変性、型引数の推論、ジェネリックな構造体への `impl`(`LUMA-T061`)は未対応。
- **C1(Luma 製コンパイラ)は未移植**。`luma exec c1.lbc -- ast|build` は「未対応です」と表示して終了コード2。移植には C1 の AST に `params`・`type_args` を足し、型検査・単相化を C0 とバイト一致させる必要がある(別 Issue)。
- 具体化の総数の上限(128)は列挙型と共通で、実測に基づく値ではない。
