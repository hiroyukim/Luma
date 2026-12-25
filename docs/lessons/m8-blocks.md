# M8: `do` ブロックと最小閉包のMIR(共有するローカルと、本体を切り出した関数)

## 解決する問題と理論用語
`times(3) do |i| total = total + i end` の `do ... end` は、関数に渡す**閉包(closure)**である。閉包は「実行するコード」と「そのコードが読み書きする外側の変数(環境、environment)」の組。MIRの課題は2つある。
- **環境をどう持つか**: Lumaのブロックは、外側のローカルを**コピーせず共有**する(ADR 0021)。`total = total + i` の結果が、ブロックの後でも見える。コンパイラの言葉では**参照によるキャプチャ(capture by reference)**。
- **SSAとの相性**: SSAは「変数を一度だけ代入される値」にする変換(mem2reg)。ところが共有するローカルは、ブロックの呼出しの**途中で別の関数に書き換えられる**ので、値にできない(エスケープする変数、address-taken)。

ブロックは**第2級**(関数の末尾の引数としてだけ渡せ、保存・返却できない。ADR 0021)で、非局所returnも無いので、閉包が呼ばれている間は、作ったフレームが必ず生きている。そのため、環境は「作ったフレームのローカルそのもの」への参照で足り、ヒープに箱を作る必要が無い(ADR 0052)。

## 小さい入力例と変換前後
```
def times(n: Int, f: (Int) -> Unit): Unit
  i = 0
  while i < n
    f(i)
    i = i + 1
  end
end

def main: Int
  total = 0
  times(3) do |i|
    total = total + i
  end
  total
end
```
`luma hir` は、ブロックを `do_block(params: ..., captures: ...)`、受ける側の `f(i)` を `block_call(f#sN)` と出す。`captures` は共有する外側のローカル(ここでは `total` だけ)で、引数 `i` は本体の中だけのローカル。

`luma ir` は、本体を別の関数(`[block-body]`)に切り出し、作る側は `make_block` で閉包の値を作る。
```
function main#s1() -> Int
  locals: total#s5: Int
  bb0 (entry):
    ...
    v3 = make_block main$block1#s7 : Fn[Int,Unit]     # 閉包の値(型は関数型。ヒープの値ではない)
    v4 = call times#s0(v2, v3) : Unit                  # 末尾の引数として渡す
    v5 = load total#s5 : Int
function main$block1#s7(i#s6: Int) -> Unit [block-body]
  locals: total#s5: Int                                 # 本体は total を、作ったフレームのまま読み書きする
  bb0 (entry):
    v0 = load total#s5 : Int
    v2 = add v0, v1 : Int
    store total#s5, v2
```
受ける側は `v7 = call_block v6(v5)` で閉包を呼ぶ。`luma ir --ssa` では、`times` の `i`・`f`・`n` は値(phi・param)になるが、`main` と本体の `total` は**メモリのまま**残る(`memory locals: total#s5`)。

## どのクラス・メソッド・データ構造に対応するか
| 理論 | 実装 |
|---|---|
| 閉包 = コード + 環境 | `MIR::MakeBlock`(本体の関数 `block_body: true` + 作ったフレーム)。インタプリタは `Interpreter::Closure`、VMは `VM::Blocks::Closure` |
| 参照によるキャプチャ | 本体関数の `captures`。インタプリタは `BlockLocals`(captures は作ったフレームのローカルへ委譲)、バイトコードは本体を `MAKE_BLOCK`…`BLOCK_END` へ展開して、作った関数のslotを共有 |
| 共有変数はSSAの値にしない | `MIR::SharedLocals`(`SSABuilder` が phi・Param を作らず、検証器が `LoadLocal`/`StoreLocal` を許す) |
| 呼出しは副作用扱い | `Optimizer::Effects` の `CallBlock => CALL` |
| 第2級・非局所returnなし | 型検査(T042・T043・T044)と、本体の `Return` が「本体の値を返す」だけであること |
| `each` | `MIR::Lowering::Closures#lower_each`(`ArrayLen`・`ArrayGet`・`CallBlock` のループ。長さは毎反復読む) |
| GCルート | 作ったフレームのローカルが既にルート。閉包はObjRefでない(ADR 0052 3) |

## 実行コマンドと期待結果
```
luma hir examples/blocks.lm
luma ir examples/blocks.lm --ssa
luma run examples/blocks.lm --via opt-interp      # 146
luma run examples/blocks.lm --via mir --gc-stress # 146
```
どの `--via`(`ast|mir|mir-interp|ssa|ssa-interp|opt|opt-interp`)も、既定の経路と同じ値を出す(`test/integration/ir_block_cli_m8_test.rb`)。

## 意図的な失敗例
- `times(3) do |i| host_close(1) end` は、Hostの組込み(fdの `host_close` など)がMIR経路の範囲外なので `LUMA-H001`(位置はその呼出し)。
- ブロックの中の `return`・`try`・`defer` は、MIRに届く前に型検査が `LUMA-T042`・`T020`・`T041` で拒否する。
- 0除算・配列の範囲外・深さ超過(R002)は、ブロックの中でも、評価器・AST経路VMと同じ位置・codeでtrapする。

## 実装の制約と、次に発展させる点
- ブロックを値として保存・返却・配列へ格納する(第2級でなくす)には、作ったフレームが生き続けるための**脱出する環境のヒープ化(ボックス化)**が要る。このとき初めて、閉包がGCのルートと所有者の規則を必要とする(M10のタスクへ渡す場合も同じ)。
- 共有ローカルがメモリに残るので、ブロックを使う関数は、畳み込み・phi化の恩恵を受けにくい。本体のインライン化(ブロックを呼出し元へ展開して共有を消す)が、次の最適化候補。性能は未測定。
- 参考: 閉包変換(closure conversion)・環境の表現は、コンパイラの教科書の標準的な題材。ここでは実装の選択を示すだけで、論文の主張は引用していない。
