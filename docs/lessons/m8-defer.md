# M8: `defer` のMIR(解放リストと、本体を切り出した関数)

## 解決する問題と理論用語
`defer do ... end` は、関数の**どの終わり方でも**(通常終了・`return`・`try` のErr伝播・trap)、登録の**逆順(LIFO)**に実行される後始末(ADR 0020)。コンパイラの言葉では**スコープ終了時の確定的な解放(cleanup / finally に近い、RAIIの手動版)**であり、ガベージコレクションでは閉じられない資源(ファイル・ソケット)を閉じるために使う。

難しい点は2つある。
- **登録は実行時**: `if` や `while` の中の `defer` は、実行された回数だけ登録される。出口(return・trap)ごとに「どのdeferが登録済みか」は静的に決まらない。
- **本体は登録時のローカルの写しを見る**: 登録の後で変数を変えても、本体は登録時の値を見る(`x = 1; defer do ... x ... end; x = 5` は 1)。

MIRの方式は2案あった(ADR 0048)。

| 案 | 内容 | 採否 |
|---|---|---|
| ブロック複製 | 出口ごとに、登録済みの本体を逆順に複製する | 不採用(ループ内の登録の回数・trapの出口が静的に決まらない) |
| **解放リスト** | 登録は命令にし、フレームごとの列へ積む。関数の終了がその列を逆順に実行する | **採用** |

## 小さい入力例と変換前後
`examples/mir_defer.lm`(抜粋)。
```
def work(acc: Array[Int], n: Int): Int
  x = n
  defer do
    acc.set(0, acc[0] * 10 + x)
  end
  x = x + 100
  x
end
```
`luma hir examples/mir_defer.lm` は、本体の式の木と、登録時に写すローカルを出す。
```
defer(captures: acc#s2, x#s5) : Unit(t2) [407,453)
  block : Unit(t2) ...
```
`luma ir examples/mir_defer.lm --opt`(抜粋)。登録の命令と、本体の関数が別に現れる。
```
function work#s0(acc: Ref[Array[Int]], n: Int) -> Int [ssa]
  ...
    v7 = defer_push work$defer2#s10(v0, v1) : Unit     # 登録時の acc と x の値を渡す
    v9 = add v1, v8 : Int                                # x = x + 100(本体は見ない)
  ...
    return v9                                            # ここで解放リストを逆順に実行する
function work$defer2#s10(acc#s2: Ref[Array[Int]], x#s5: Int) -> Unit [ssa] [defer-body]
  ...
```
**`return` の前に本体は並ばない**。LIFOの実行は、MIRの意味(「Returnとtrapの前に、解放リストを逆順に実行する」)が決める。

## 対応するクラス・メソッド・データ構造
| 概念 | 場所 |
|---|---|
| 本体の写し(captures)の決定 | `HIR::Lowering::Defers#lower_defer`、`HIR::ExposedReads`(代入より先に読まれるローカル) |
| 登録の命令・本体の関数 | `MIR::DeferPush`、`MIR::Function#defer_body`、`MIR::Lowering::Defers` |
| 解放リストの実行(MIRインタプリタ) | `MIR::Interpreter#call`・`#run_defers`(フレームの `defers`) |
| バイトコードへの展開 | `MIR::BytecodeGen::Defers`(既存の `DEFER`・`DEFER_END` の領域へ本体を展開) |
| 検証・分類 | `MIR::Verifier::DeferChecks`(M017・M018)、`Optimizer::Effects`(`DeferPush`: writes_state/io) |
| 資源(Host) | `MIR::ResourceOp`、`Host::Resources`(偽I/O) |

## 実行コマンドと期待結果
```sh
ruby -Ilib bin/luma run examples/mir_defer.lm                       # 1040214
ruby -Ilib bin/luma run examples/mir_defer.lm --via mir-interp --gc-stress   # 1040214
ruby -Ilib bin/luma ir examples/mir_defer.lm --opt                   # defer_push が3つ。順序は変わらない
```
値は `r * 10000 + acc[0]`。`r` は `x` の最終値 104、`acc[0]` は本体の実行順(ループで登録した `i = 1`・`i = 0` の本体、`x = 4` の本体の逆順)の結果 214。資源のclose(`h`)も、同じ解放リストの先頭(最後に登録)から実行される。

意図的な失敗例(本体の失敗は元の失敗に付加される)。
```
def w(z: Int): Int
  defer do
    t = 1 % z
  end
  10 / z
end
def main: Int
  w(0)
end
```
`luma run --via mir` は `error[LUMA-R001]: division by zero (/)`(`10 / z` の位置)と、`note: a deferred block also failed: LUMA-R001: ...(%)` を出す。AST経路と同じ。範囲外(`do` ブロック・`host_write_line` など)は `LUMA-H001`。

## 実装の制約と、次に発展させる点
- 最適化は `DeferPush` を消さず・動かさない(`io`/`writes_state` の分類)。本体の関数は普通の関数としてSSA化・最適化される。登録時の値が定数に畳まれても、本体へ渡す値(定数)は保たれる。
- 本体はMIRインタプリタでは別フレーム(呼出しの深さは増えない)、バイトコードでは `DEFER` 領域への展開。VM・Verifier・`.lbc` は変えていない。
- 実ファイルの資源、閉じ忘れの検出、タスクキャンセル時のdefer(M10)は未対応。ループ内の登録は反復ごとに写しを作る(未最適化)。
- 次に発展させる点: 本体が読まない値を写さない(済み)に加えて、本体が1回だけの登録(ループ外)の本体を出口へインライン化する最適化(登録の位置が静的に決まる場合だけ)。
