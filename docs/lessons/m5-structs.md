# M5: 構造体(公称型・不変フィールド)

## 解決する問題と理論用語
複数の値を1つの名前付きの型にまとめる。**公称型**(nominal typing)は、型の同一性を「名前」で決める。`A` と `B` が同じ形のフィールドを持っても別の型で、`B` の値を `A` の引数へ渡すと型エラーになる。**不変**(immutable)は、フィールドを作った後に書き換えられないことで、共有しても別の変数から変わって見えない。仕様の根拠は設計書3.4・3.6、決めた細部は ADR 0013。

## 小さい入力例と変換前後
```ruby
struct User
  name: String
  age: Int
end

def main: Int
  u = User.new(name: "Ada", age: 30)
  u.age
end
```
`ruby -Ilib bin/luma ast examples/structs.lm` の木(抜粋): `StructDef(User, [FieldDecl(name, String), FieldDecl(age, Int)])`、`FieldGet(Var(u), age)`。

バイトコード(`u.age` の部分): `CONST "Ada"; CONST 30; NEW_STRUCT 0; STORE_LOCAL 0; LOAD_LOCAL 0; GET_FIELD 0,1`。`--trace` で値スタックが `[Ada]` → `[Ada, 30]` → `[User("Ada", 30)]` → `[30]` と変わる様子を見られる。

## 理論と実装の対応
| 理論・概念 | 実装 |
|---|---|
| 構造体宣言・生成・参照の構文 | `Parser::Structs`、`AST::StructDef`/`StructNew`/`FieldGet`(`lib/luma/ast/structs.rb`) |
| 公称型・フィールド型の検査 | `TypeChecker::Structs`(型は名前のシンボル `:User`) |
| 値は左から右に評価 | 生成式の引数は宣言順(`T014`)、`Compiler::Structs#emit_struct` が積む順 |
| 型検査後の構造体表 | `Bytecode::StructType`、`Program#structs` |
| 生成・参照の命令 | `NEW_STRUCT i`、`GET_FIELD [i, j]`(`VM::ValueOps#struct_op`) |
| 不変な実行時の値 | `Luma::StructValue`(freeze済み) |
| 実行前の安全検査 | `Verifier::StructTable`(構造体表)、`Verifier::StructEffects`(命令の型) |
| 基準となる意味 | `Evaluator#eval_struct`。VMとの差分テストで値とtrapを比較 |

## 実行コマンドと期待結果
```sh
ruby -Ilib bin/luma run examples/structs.lm          # => 36
ruby -Ilib bin/luma run --trace examples/structs.lm  # NEW_STRUCT / GET_FIELD を含むtrace
ruby -Ilib bin/luma ast --json examples/structs.lm
```
`examples/structs.lm` は `Ada`(3バイト)を持つ `User` の年齢を1つ進めた値 31 に、`size` の 2、名前のバイト長 3 を足して 36。

意図的な失敗例。

```
User.new(name: 1, age: 20)            # LUMA-T001 フィールドの型の不一致
User.new(name: "A")                   # LUMA-T014 フィールドの不足
User.new(age: 1, name: "A")           # LUMA-T014 宣言順でない(初版の制限)
u.mail                                # LUMA-T015 存在しないフィールド
u.age = 3                             # LUMA-P003 フィールドへの代入構文は無い(不変)
User.new("A", 20)                     # LUMA-P005 位置引数は無い
```
手書きのバイトコードで `GET_FIELD` に構造体でない値を渡すと、Verifierが LUMA-V012 で実行前に拒否する。

## 実装の制約と次に発展させる点
- 引数は宣言順のみ。順不同にするには、評価順を保ったまま並べ替える命令かローカルへの退避が要る。
- 構造体の比較・表示、メソッド、ジェネリクス構造体は未対応。
- 値はRubyのオブジェクトのまま。自作ヒープとGCに載せるのは別のIssue。
- 次は `Array[T]` と添字(ADR 0006の `[` の曖昧さの決定が先)、そのあと列挙型(M6)。
