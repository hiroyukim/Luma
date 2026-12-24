# M8: 列挙型・case/in・Option/ResultのMIR(タグ付きの不変ヒープ値と、case の分岐への展開)

## 解決する問題と理論用語
文字列は不変、配列は可変、構造体は不変で「ヒープ値がヒープ値を持つ」(`m8-heap-mir.md`、`m8-heap-arrays.md`、`m8-heap-structs.md`)。列挙型(代数的データ型・タグ付き共用体)は、**どの変種(コンストラクタ)か**というタグと、その変種のpayloadを持つ不変のヒープ値である(ADR 0018)。`Option[T]`・`Result[T,E]` は、標準preludeの単相化済みの列挙型で、特別扱いは要らない(ADR 0019)。MIRに入れるとき、次の点を決めた(ADR 0039・0040)。
- **型が宣言と使用から増える**: `enum Shape` を書くと `Ref[Shape]`、`Option[Int]` を使うと `Ref[Option[Int]]` が型表に増える。自己再帰の `List = Nil | Cons(Int, List)` は、自分のIDを先に予約して表に載せる。`Bytes` を持つ列挙型や、列挙型を挟まずに自分自身を含む構造体は表に載らず `LUMA-H001`。
- **`case` は「判定の連鎖」に展開する**(パターンマッチのコンパイル): 対象を**1回だけ**評価して値にし、腕を上から `IsVariant`(タグの判定)→`branch` で試す。選ばれた腕の入口で、束縛するpayloadだけを `VariantField` で読む。判定の前には読まない(別の変種のpayloadを読むとtrapする)。最後の腕は、網羅済みなので判定しない。
- **束縛は腕ごとの新しいローカル**: 腕の `Circle(r)` の `r` は、外側の `r` を隠すだけで書き換えない。
- **trapと分類**: `VariantField` は別の変種ならR004でtrapしうるので、最適化器は結果が未使用でも消さない(ADR 0040)。割当て(`NewVariant`)と判定(`IsVariant`)は、未使用なら消せる。
- **GCルート**: payloadは列挙値オブジェクトの `fields` に入り、GCが辿る。`case` の対象の値は値環境(ルート)にあるので、腕の中の割当てで回収されない。

## 小さい入力例と変換前後
```ruby
enum Shape
  Circle(Int)
  Rect(Int, Int)
  Empty
end
def area(s: Shape): Int
  case s
  in Circle(r)
    3 * r * r
  in Rect(w, h)
    w * h
  in Empty
    0
  end
end
```
`luma hir` は `types: ..., t5=Ref[Shape]` と `enums: Shape(Circle(Int), Rect(Int, Int), Empty)` を出し、`case`・`arm Rect(w#s6, h#s7)` の木を出す。`luma ir`(可変ローカル。抜粋):
```
  bb0 (entry):
    v0 = load s#s4 : Ref[Shape]
    v1 = is_variant v0, Circle : Bool
    branch v1, bb1, bb2
  bb1:
    v2 = variant_field v0, Circle.0 : Int
    store r#s5, v2
    ...
    store %t20#s20, v7
    jump bb5
  bb2:
    v8 = is_variant v0, Rect : Bool
    branch v8, bb3, bb4        # 最後の腕(Empty)は判定せず bb4 に入る
```
`new_variant Rect, v1, v2 : Ref[Shape]`(payloadは宣言順)、引数なしは `new_variant Empty : Ref[Shape]`。結果は隠しローカル `%t20` に代入して `bb5` で合流する(`if` と同じ。`--ssa` でphiになる)。

## 理論とクラス・メソッドの対応
| 概念 | 場所 |
|---|---|
| 宣言と使用から増える型表と参照型 `Ref[Shape]`・自己参照の予約 | `HIR::TypeTable`(`id_of`・`enum?`・`variants_of`・`variant_index`・`enum_ids`・`heap_ref?`) |
| 載せられない宣言を先に決める(不動点) | `HIR::RejectedDeclarations` |
| 列挙型のHIR(生成・case・腕・束縛) | `HIR::VariantNew`/`Case`/`CaseArm`、`HIR::Lowering::Enums`(束縛は `bind_payload` が新しいローカルにし、`restore_shadowed` が外側の同名を戻す) |
| case の分岐への展開(パターンマッチのコンパイル) | `MIR::Lowering::Variants#lower_case`(`IsVariant` → `branch`、腕の入口で `VariantField`) |
| 列挙型のMIR命令 | `MIR::NewVariant`/`IsVariant`/`VariantField` |
| 型検証(M013・M016・M008) | `MIR::Verifier::EnumChecks` |
| 副作用の分類表 | `MIR::Optimizer::Effects::TABLE`(`NewVariant` は割当て、`IsVariant` は `reads_state`、`VariantField` は `may_trap`) |
| MIRインタプリタ | `MIR::Interpreter::HeapOps#variant_step`(`Heap#allocate_enum`、別の変種はR004) |
| バイトコードへの下げ方 | `MIR::BytecodeGen::HeapOps#generate_enum_operation`(`NEW_VARIANT`/`IS_VARIANT`/`GET_VARIANT_FIELD`、列挙型表 `enum_table`) |

### GCルートと列挙型
`Pair(Leaf("a"), Leaf("b"))` の割当ての順は 文字列"a" → `Leaf` → 文字列"b" → `Leaf` → `Pair` で、回収の時点で、すでに作った一時値が生きている(回収後の生存数 `[0, 1, 2, 3, 4]`)。関数から返された列挙値のpayload(配列・文字列)や、payloadの配列に後から `push` した文字列も、列挙値が生きていれば生きている。腕で束縛した文字列は、腕の中の `"\#{s}x"` の割当てで回収されない。

## 実行コマンドと期待結果
```sh
ruby -Ilib bin/luma hir examples/mir_enum.lm                    # enums: 行、case・arm の木
ruby -Ilib bin/luma ir examples/mir_enum.lm --opt               # new_variant・is_variant・variant_field が残る
ruby -Ilib bin/luma run examples/mir_enum.lm --via mir          # 2416(AST経路と同じ)
ruby -Ilib bin/luma run examples/mir_enum.lm --via opt-interp --gc-stress --gc-stats
```
最後のコマンドは、同じ `2416` を標準出力に、`gc: allocations=N collections=N ...` を標準エラーに出す。

意図的な失敗例:
- `try(g())` を含む関数や `defer` は `LUMA-H001`(別Issue)、終了コード2。
- `enum B` / `Raw(Bytes)` は、該当のpayloadの型で `LUMA-H001`。`enum Box[T]` も宣言の位置で `LUMA-H001`。
- `case A(0) in A(n)  5 / n` は、全経路で `LUMA-R001`、終了コード1(trapは列挙型の命令ではなく除算が起こす)。
- 壊したMIR(`NewVariant` のpayloadの型違い・個数違い、`VariantField` の添字違いは `LUMA-M016`、対象が `Int` などは `LUMA-M013`)。`test/unit/mir_enum_verifier_payload_m8_test.rb` に例がある。手書きMIRで別の変種を読むと `LUMA-R004`(MIRインタプリタもVMも同じ)。

## 実装の制約と、次に発展させる点
- `try(expr)`(`Err` を早期returnに展開する)と `defer`(関数の終わりの後始末)は別Issue。`try` は `IsVariant` + `Return` への展開で書ける。
- 使われない束縛の `VariantField` は、最適化後も残る(trapしうる命令を、判定に支配された文脈を知らない最適化器が保守的に残す。ADR 0040)。「判定に支配された `VariantField` はtrapしない」という解析を足せば消せる。case-of-known-constructor(`case Circle(3)` を直接 `3` にする)も未実施。
- 列挙型の比較・表示・補間、利用者のジェネリックな列挙型、`impl` は未対応。
- ルートは保守的(値環境全体)。精密なルートは生存解析が要る。
