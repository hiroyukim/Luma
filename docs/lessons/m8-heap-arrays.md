# M8: 配列(可変ヒープ値)のMIRと範囲外trap

## 解決する問題と理論用語
文字列(`m8-heap-mir.md`)は不変だった。配列は**可変**で、複数の変数が同じ配列を指す(**別名・エイリアス**)。MIRに入れるとき、文字列では出なかった問題が3つ出る(ADR 0033・0034)。
- **型が増える**: `Array[Int]`・`Array[String]`・`Array[Array[Int]]` のように、型が実行前に決まる範囲で無限にある。固定の型表では足りないので、型表を動的にする(最初に現れた順にIDを割り当てる)。MIR上の型は `Ref[Array[Int]]`(ObjRefを指す参照)。
- **書き換えと順序**: `push`/`set` は配列の中身を変える(`writes_state`)。`xs[i]` はその中身を読む(`reads_state`)。順序を入れ替えると値が変わるので、最適化器は動かさない。範囲外の読み書きはtrapする(`may_trap`)ので、結果が未使用でも消さない。
- **trapの表し方**: ゼロ除算は「比較→分岐→`trap` 終端」というCFGの辺にした(ADR 0027)。範囲外は、長さを返す命令も言語APIも無く、診断のメッセージが実行時の値(添字と長さ)を含むので、**命令自身がtrapする**(ADR 0034)。

## 小さい入力例と変換前後
```ruby
def main: Int
  a = [10, 20]
  a.push(30)
  a[2]
end
```
`luma ir`(可変ローカル。抜粋): リテラルは要素を左から右に評価してから `new_array`、`push`・添字は対象と引数を評価してから1命令。
```
    v0 = const 10 : Int
    v1 = const 20 : Int
    v2 = new_array v0, v1 : Ref[Array[Int]]
    store a#s1, v2
    ...
    v6 = array_push v4, v5 : Unit
    ...
    v10 = array_get v8, v9 : Int
```
`luma ir --opt` でも `array_push` と `array_get` は残る(結果が使われなくても、`array_get` はtrapしうるので消えない)。使われない配列を作るだけの文(`b = [1, 2]`)は、ログ付きで消える。ただし、その要素を作る式(`[f(x), 1 / z]` の呼出しや除算)は別の命令で、消えない。

`a[3]`(長さ3)は、全ての経路で同じ `LUMA-R003`(`array index 3 is out of range (length 3)`、Spanは `a[3]` 全体)でtrapする。`xs.set(i, v)` の範囲外は、Spanが呼出し式全体。

## 理論とクラス・メソッドの対応
| 概念 | 場所 |
|---|---|
| 動的な型表と参照型 `Ref[Array[T]]` | `HIR::TypeTable`(`id_of` が配列型を割り当て、`element_of` が要素型、`heap_ref?`) |
| 配列のHIR | `HIR::ArrayLit`/`Index`/`ArrayPush`/`ArraySet`、`HIR::Lowering::Arrays` |
| 配列のMIR命令 | `MIR::NewArray`/`ArrayGet`/`ArrayPush`/`ArraySet`、`MIR::Lowering::HeapValues#lower_array_node` |
| 左から右の評価順(対象→添字→値) | `lower_array_node` の `operands`(フィールドの並び順に下げる) |
| 型検証(M013・M014・M008) | `MIR::Verifier::TypeChecks#check_array_types` |
| 副作用の分類表 | `MIR::Optimizer::Effects::TABLE`(`NewArray` だけが消せる) |
| MIRインタプリタ | `MIR::Interpreter::HeapOps#array_step`(範囲外は `Luma::Trap.index_out_of_range`) |
| バイトコードへの下げ方 | `MIR::BytecodeGen#generate_array_operation`(`NEW_ARRAY`/`INDEX_GET`/`ARRAY_PUSH`/`ARRAY_SET`、配列型表) |

### GCルートと配列
配列の要素(ObjRef)は、配列オブジェクトの `fields` に入っていて、GCが辿る。だから「変数に入っていない要素」(関数から返された配列の中の文字列など)も、配列が生きていれば生きている。MIRインタプリタのルート(全フレームの値環境とローカル)と、バイトコード経路の隠しslotは、文字列と同じ仕組みのまま。`[[1], [2]]` を `--gc-stress` で動かすと、内側の配列を作った後、外側を作る前の回収で、内側が生きている(生存数 0 → 1 → 2)。

## 実行コマンドと期待結果
```sh
ruby -Ilib bin/luma hir examples/mir_array.lm                     # types: ... t5=Ref[Array[Int]], t6=Ref[Array[String]]
ruby -Ilib bin/luma ir examples/mir_array.lm --opt                # array_push・array_set・array_get が残る
ruby -Ilib bin/luma run examples/mir_array.lm --via mir           # 13006(AST経路と同じ)
ruby -Ilib bin/luma run examples/mir_array.lm --via opt-interp --gc-stress --gc-stats
```
最後のコマンドは、同じ `13006` を標準出力に、`gc: allocations=N collections=N ...` を標準エラーに出す。

意図的な失敗例:
- `a = [1, 2]` の後で `a[2]`: 全経路で `LUMA-R003`、終了コード1。
- `a.each do |v| ... end` は `LUMA-H001`(`do` ブロックは未対応)。`Array[Bytes]` や構造体の配列も `LUMA-H001`。
- 壊したMIR(`NewArray` の要素に `Ref[String]`、`ArrayGet` の対象に `Int` など)は `LUMA-M014`/`LUMA-M013`。`test/unit/mir_array_verifier_m8_test.rb` に例がある。

## 実装の制約と、次に発展させる点
- 長さ・`pop`・`each`・添字代入は言語に無いのでMIRにも無い。ブロック(`do`)を入れるときに、`ARRAY_LEN` に対応する命令と、ループのlowering(ADR 0021)を決める。
- 構造体・列挙型のフィールド(ヒープ値を持つヒープ値)も、同じ型表の拡張(要素型・フィールド型の検査)で足せる。
- 範囲内と分かる添字のチェック除去、配列の読み書きの命令移動(エイリアス解析が要る)は未実施。分類表は保守的に倒している。
- ルートは保守的(値環境全体)。精密なルートは生存解析が要る。
