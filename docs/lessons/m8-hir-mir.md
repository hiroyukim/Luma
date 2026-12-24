# M8: 型付きHIRとMIR/CFG

## 解決する問題と理論用語
これまでは型付きAST(`TypedNode`)から直接バイトコードを作っていた。最適化や検証を載せるには、構文(AST)とは別に、次の2つの中間表現(IR)が要る(設計書4・6・10節、ADR 0027)。
- **HIR(High-level IR)**: 名前と型が**解決済み**の木。変数は名前の文字列ではなく `SymbolId`、型は `TypeId`。構文糖(単項 `+`、`elsif`)は消えている。
- **MIR(Mid-level IR)**: 関数ごとの**制御フローグラフ(CFG)**。**基本ブロック**(命令の列)が、`jump / branch / return / trap` のいずれかの**終端**で終わる。`if`・`while`・短絡は、ブロックと辺になる。
- **検証器**: 作ったIRが不変条件(全ブロックに終端、全ブロックに到達可能、ジャンプ先が存在、値は使う前に全経路で定義済み)を満たすか確かめる。
- **最適化なし/ありの比較**: この段階は「最適化なし」。参照評価器・AST経路のVMと値・trapが一致することを、差分テストで確かめる。

範囲はInt/Bool/Unit、ローカル、算術・比較・短絡、if/while、関数、`return`、ゼロ除算・再帰上限のtrap。範囲外は `LUMA-H001`。SSAと最適化は #27。

## 小さい入力例と変換前後
```ruby
def main: Int
  x = 10
  y = 0
  x / y
end
```
`luma hir` の出力(抜粋。各行は `種類 : 型(TypeId) [バイト範囲)`):
```
function main#s0() -> Int(t0)
  body:
    block : Int(t0)
      local.set x#s1 : Unit(t2)
        const 10 : Int(t0)
      ...
      binary div : Int(t0)
        local.get x#s1 : Int(t0)
        local.get y#s2 : Int(t0)
```
`luma ir` の出力(抜粋):
```
function main#s0() -> Int
  bb0 (entry):
    ...
    v6 = const 0 : Int
    v7 = eq v5, v6 : Bool      # 除数が0か
    branch v7, bb1, bb2
  bb1:
    trap division-by-zero (/)   # 0ならtrap(終端)
  bb2:
    v8 = div v4, v5 : Int       # 0でないと確かめた後の除算
    return v8
```
`/` は「0判定 → branch → Trap終端 / 除算」に展開される。除算が結果を使わなくても、`Trap` 終端への辺が残るので、最適化(#27)で消してはいけないことが見える(設計書6節)。

## どのクラス・メソッドに対応するか
| 理論 | 実装 |
|---|---|
| 明示的ID | `Luma::SymbolId`/`TypeId`/`ValueId`/`BlockId`(`lib/luma/ids.rb`)。クラスが違えば同じ添字でも等しくない |
| 型付きHIR | `Luma::HIR`(`lib/luma/hir.rb`)、`HIR::Lowering`(型付きAST→HIR)、`HIR::Printer`(`luma hir`) |
| MIR・CFG | `Luma::MIR`(`lib/luma/mir.rb`)。命令 `Const/LoadLocal/StoreLocal/Unary/Binary/Call`、終端 `Jump/Branch/Return/Trap`、`Block`、`Function`、`Program` |
| HIR→MIR | `MIR::Lowering`。`lowering_control.rb` が if・while・短絡・除算の0判定、`lowering_blocks.rb` がブロックの構築 |
| 検証器 | `MIR::Verifier`(LUMA-M001〜M008) |
| 実行 | `MIR::BytecodeGen`(MIR→既存バイトコード→VM)と `MIR::Interpreter`(MIRを直接実行) |
| 経路の選択 | `luma run x.lm --via ast|mir|mir-interp`(`Luma::CLI::IrCommands`) |

## 実行コマンドと期待結果
```sh
ruby -Ilib bin/luma hir examples/mir.lm     # 型付きHIRの木
ruby -Ilib bin/luma ir examples/mir.lm      # MIRのブロックと終端
ruby -Ilib bin/luma run examples/mir.lm --via ast          # 7(従来の経路)
ruby -Ilib bin/luma run examples/mir.lm --via mir          # 7(MIR→バイトコード→VM)
ruby -Ilib bin/luma run examples/mir.lm --via mir-interp   # 7(MIRインタプリタ)
```
3つの経路はどれも `7`、trapも同じ診断(code・位置・メッセージ)で、終了コード1になる。

意図的な失敗:
```ruby
def main: Int
  s = "hello"
  1
end
```
`luma ir` は `error[LUMA-H001]: ... is not supported by the HIR/MIR pipeline yet` を、文字列リテラルの位置で報告して終了コード2になる(常に成功するスタブにしない)。型エラー(`true + 1`)は、IRを作る前に従来どおり `LUMA-T001` で報告される。

MIR検証器の失敗(M001〜M008)は、コンパイラの内部の誤りを止めるためのもの。`test/unit/mir_verifier_m8_test.rb` で、壊したMIRを手で組み立てて確かめている。

## 実装の制約と、次に発展させる点
- 文字列・構造体・列挙型・配列・`defer`・`do`・ジェネリクス・`interface` はMIRに無い(ヒープ値とGCルートの表し方が先に要る)。
- MIRのバイトコードへの下げ方は素朴(値ごとにslot)。`Trap` 終端は、VMに命令を足さず「必ずtrapする除算」に下げている(ADR 0027 判断5)。
- 次: #27 でSSA(支配木・phi挿入・変数名の付け替え)とSSA検証器、定数畳み込みなどの基本最適化。最適化は「評価順・副作用・trapを保存する」ことを、この差分テストの枠組みで確かめる。
