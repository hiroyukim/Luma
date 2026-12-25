# M8: 構造体(不変のヒープ値)のMIRとGCルート

## 解決する問題と理論用語
文字列は不変、配列は可変だった(`m8-heap-mir.md`、`m8-heap-arrays.md`)。構造体は**公称型で不変**(ADR 0013)なヒープ値で、**ヒープ値がヒープ値を持つ**(フィールドが文字列・配列・別の構造体)。MIRに入れるとき、次の点を決めた(ADR 0035・0036)。
- **型が宣言から増える**: `struct User` を書くたびに型 `Ref[User]` が増える。型表は、宣言された構造体の名前とフィールドの型を持ち、最初に引かれた順に `t5...` を割り当てる(フィールドの型が先)。フィールドに `Bytes` があるもの(列挙型は #34 で対象になった)、自分自身を直接含むものは、表に載らず `LUMA-H001`。
- **読みは分類するが、書きは存在しない**: フィールドの更新手段は言語に無い。MIRにも書込み命令は無い。`FieldGet` はtrapしないが、将来の更新に備えて `reads_state` とした(ADR 0036)。
- **評価順**: `P.new(x: f(), y: g())` は `f()`、`g()` の順に評価してから割り当てる。割当てが先ではない。
- **GCルート**: 構造体のフィールドは、構造体オブジェクトの `fields` に入っていて、GCが辿る。値環境(変数に入っていない一時値)が構造体の割当て中もルートであることが、文字列・配列と同じ仕組みで守られる。

## 小さい入力例と変換前後
```ruby
struct User
  name: String
  age: Int
end
def main: Int
  u = User.new(name: "Ada", age: 30)
  u.age + bytesize(u.name)
end
```
`luma hir` は、`types: ..., t5=Ref[User]` と `structs: User(name: Ref[String], age: Int)` を出す。`luma ir`(可変ローカル。抜粋):
```
    v0 = new_string "Ada" : Ref[String]
    v1 = const 30 : Int
    v2 = new_struct v0, v1 : Ref[User]
    ...
    v5 = get_field v4, 1 (age) : Int
```
`new_struct` のオペランドは宣言順(`name`、`age`)。`get_field v4, 1 (age)` は、宣言順の位置と名前を持つ。`luma ir --opt` では、使われない `new_struct` と `get_field` は、理由付きで消える(trapせず状態も書かないので)。ただし、フィールドを作る式の呼出し・除算(`P.new(x: tick(log, 1), y: 2 / z)` の `tick` と除算)は別の命令で、消えない。

## 理論とクラス・メソッドの対応
| 概念 | 場所 |
|---|---|
| 宣言から増える型表と参照型 `Ref[User]` | `HIR::TypeTable`(`id_of` が構造体型を割り当て、`fields_of`・`field_index`・`struct_ids`、`heap_ref?`) |
| 構造体のHIR | `HIR::StructNew`/`FieldGet`、`HIR::Lowering::Structs`(`intern_structs` が範囲外のフィールドをH001にする) |
| 構造体のMIR命令 | `MIR::NewStruct`/`FieldGet`、`MIR::Lowering::HeapValues#lower_struct_node` |
| 左から右の評価順(フィールド→割当て) | `lower_struct_node`(フィールドを下げてから `NewStruct`) |
| 型検証(M013・M015・M008) | `MIR::Verifier::StructChecks` |
| 副作用の分類表 | `MIR::Optimizer::Effects::TABLE`(`NewStruct` は割当て、`FieldGet` は `reads_state`) |
| MIRインタプリタ | `MIR::Interpreter::HeapOps#struct_step`(`Heap#allocate_struct`) |
| バイトコードへの下げ方 | `MIR::BytecodeGen::HeapOps#generate_struct_operation`(`NEW_STRUCT`/`GET_FIELD`、構造体表 `struct_table`) |

### GCルートと構造体
構造体のフィールド(ObjRef)は `fields` にあり、`Heap#mark` が辿る。`[Team.new(lead: User.new(...), ...)]` のように入れ子を作ると、割当ての順は 文字列 → 内側の `User` → 外側の `Team` で、回収の時点で、すでに作った一時値が生きている(回収後の生存数 `[0, 1, 2]`)。関数から返された構造体のフィールドの文字列や、構造体の中の配列に後から `push` した文字列も、構造体が生きていれば生きている。

## 実行コマンドと期待結果
```sh
ruby -Ilib bin/luma hir examples/mir_struct.lm                    # types: ... t5=Ref[User], t6=Ref[Array[Int]], t7=Ref[Team] と structs: 行
ruby -Ilib bin/luma ir examples/mir_struct.lm --opt               # new_struct・get_field が残る(使われているので)
ruby -Ilib bin/luma run examples/mir_struct.lm --via mir          # 6326(AST経路と同じ)
ruby -Ilib bin/luma run examples/mir_struct.lm --via opt-interp --gc-stress --gc-stats
```
最後のコマンドは、同じ `6326` を標準出力に、`gc: allocations=N collections=N ...` を標準エラーに出す。

意図的な失敗例:
- フィールドが `Bytes` の構造体(`struct B` / `data: Bytes`)は、該当のフィールドで `LUMA-H001`、終了コード2。
- `p.x / p.y` で `p.y` が0: 全経路で `LUMA-R001`、終了コード1(trapは構造体の命令ではなく除算が起こす)。
- 壊したMIR(`NewStruct` のフィールドの型違い・個数違い、`FieldGet` の名前違いは `LUMA-M015`、対象が `Int` などは `LUMA-M013`)。`test/unit/mir_struct_verifier_m8_test.rb` に例がある。

## 実装の制約と、次に発展させる点
- フィールドの書込み・`with`・比較・表示は言語に無いのでMIRにも無い。入れるときは、`writes_state` の命令と、`FieldGet` の動かせる範囲(エイリアス解析)を決める。
- フィールドの型が列挙型(`Option`)の構造体は、#34(`m8-heap-enums.md`、ADR 0039)で型表を拡張して対象になった。`Bytes` を持つ列挙型のフィールドは `LUMA-H001`。
- `impl`/`interface` のメソッド呼出し(フラット化済みの `Call`)は、`impl` 宣言がH001なので未対応。
- ルートは保守的(値環境全体)。精密なルートは生存解析が要る。脱出解析(割当てを消す・スタックに置く)は未実施。
