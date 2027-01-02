# M8: ジェネリクス(単相化)のHIR・MIR化

## 解決する問題と理論用語
`def id[T](x: T): T` は、Intにも文字列にも使える1つの定義だが、MIRの型は `Int`(即値)と `Ref[String]`(ヒープ参照)で**表現が違う**。そこで**単相化**(monomorphization)を使う。呼出し `id[Int](3)` ごとに、型パラメータ `T` を `Int` に置き換えた別の関数 `id[Int]` を作り、通常の関数として扱う。MIR以降は「型パラメータ」を知らない。利点は単純さと速さ、代償はコードの増加(特殊化の総数256・深さ8の上限、ADR 0022)。列挙型 `enum Box[T]` も同じで、使われた `Box[Int]`・`Box[String]` が別々の型になる。

## 小さい入力例と変換前後
```ruby
def id[T](x: T): T
  x
end
def main: Int
  id[Int](40) + bytesize(id[String]("hé"))
end
```
- 型検査(単相化)の後: 関数は `id[Int]`・`id[String]`・`main` の3つ。呼出しは `Call(id[Int])`・`Call(id[String])`。雛形 `id` は残らない。
- `luma hir examples/mir_generic.lm`: `function id[Int]#s1(x#s8: Int) -> Int(t0)`、`function id[String]#s2(x#s9: Ref[String]) -> Ref[String]`、`enums: Box[Int](Full(Int), Empty)`、`types: ... t5=Ref[Box[Int]]`。
- `luma ir examples/mir_generic.lm --ssa`: 関数 `id[Int]`・`id[String]` が別のCFGとして並ぶ。

## どのクラス・メソッドに対応するか
| 理論 | 実装 |
|---|---|
| 単相化(特殊化の生成) | `TypeChecker::Specialization#instantiate_function`(ADR 0022)。型付きの木の根の子に `f[Int]` を並べる |
| 上限と診断 | `MAX_FUNCTION_INSTANCES = 256`・`MAX_INSTANTIATION_DEPTH = 8`、T022(HIRでH001にすり替えない) |
| 雛形を下げない | `HIR::Lowering::Statements#reject_unsupported_items`・`Enums#intern_enums`(`params` が空の宣言だけ) |
| 単相化した型を型表へ | `HIR::TypeTable`(入力は `TypedNode#enums`、`Box[Int]` は使われた位置で載る) |
| 範囲外の具体化の拒否 | `HIR::RejectedDeclarations`(`Box[Bytes]` を使う位置だけH001) |

## 実行コマンドと期待結果
```sh
ruby -Ilib bin/luma run examples/mir_generic.lm              # 145(AST経路)
ruby -Ilib bin/luma run examples/mir_generic.lm --via mir-interp --gc-stress   # 145
ruby -Ilib bin/luma hir examples/mir_generic.lm
```
意図的な失敗例:
- 多相再帰 `def grow[T](x: T): Int` が `grow[Array[T]]([x])` を呼ぶと、型の特殊化が増え続けるので、`LUMA-T022`(型検査。`--via mir` でも同じcodeで止まる)。
- ジェネリックな関数の本体の `try(...)` は、#38 のマージ後は単相化した実体ごとにMIR化される。
- `struct Box[T]` は #92 で対応した([ADR 0130](../adr/0130-generic-structs.md)、[教材](m12-generic-structs.md))。

## 制約と次に発展させる点
- 型パラメータ制約(`T: Show`)・interfaceは #36 の決定待ちで、H001のまま。
- ジェネリックな構造体は #92 で対応した(ADR 0130)。MIR への下げ方は、列挙型 `Box[Int]` と同じく、使われた具体化(`Pair[Int,String]`)を型表へ載せる。
- 特殊化の数だけ関数とバイトコードが増える。コードサイズの上限は未設定(実測していない)。
