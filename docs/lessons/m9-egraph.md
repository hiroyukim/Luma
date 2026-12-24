# M9: e-graphと基準最適化の比較(等式飽和の実験)

対象: Issue #28・#29・#30。ADR [0029](../adr/0029-m9-egraph-base.md)・[0031](../adr/0031-m9-egraph-rules.md)・[0037](../adr/0037-m9-egraph-compare.md)・[0038](../adr/0038-m9-egraph-measurement.md)。研究記録は [R002](../research/R002-egraph.md)。この教材は、e-graphを「採用した」宣伝ではなく、基準の最適化器(M8)と並べて**何が変わり、何が変わらなかったか**を観察するためのもの。

## 解決する問題

`(x + 2) + 3` を `x + 5` にしたい。基準の最適化器(定数畳み込み・コピー伝播・不要計算削除。順序の固定されたパス)は、`2 + 3` が**隣り合っていない**ので畳めない。括弧付けを `x + (2 + 3)` に変える(結合律)規則を足すと畳めるが、規則を書き換えとして**一方向に**適用すると、次の問題が出る。

- 書換えの順序に結果が依存する(先に可換律を使うか、結合律を使うか)。
- 一度書き換えると元の形を失うので、あとで別の規則の前提に合わなくなる。

**e-graph**(等価グラフ)は、同じ値を表す式を**全部まとめて**持つ。規則は「新しい等価な式を足す」だけで、何も捨てない。最後に、コスト(命令数の重み付き和)が最小の式を1つ選ぶ(**抽出**)。書換えの順序に依らないが、式の数が増えるので**上限**が要る。これを**等式飽和**と呼ぶ(R002。論文は抄録のみ確認)。

## 小さい入力例と前後

`examples/egraph.lm` の `shift`(`(x + 2) + 3`)。

```
$ ruby -Ilib bin/luma ir examples/egraph.lm --egraph
...
[egraph] shift extract
  before: v4 = ((v0 + 2) + 3)
  after:  v4 = (5 + v0)
  reason: region cost 4 -> 2 (const 1, leaf 0, add 1, sub 1, mul 2); saturated, 10 rule applications in 4 rounds
```

`(5 + v0)` は `x + 5` と同値(可換律で並びが違う。同点は表示文字列の辞書順で決める。ADR 0031 第5節)。
`--opt`(基準)では、同じ関数は `add (add x, 2), 3` のまま残る。値は変わらない。

```
$ ruby -Ilib bin/luma run examples/egraph.lm --via egraph   # 22
$ ruby -Ilib bin/luma run examples/egraph.lm --via opt      # 22
```

## 用語とクラスの対応

| 用語 | 意味 | 実装 |
|---|---|---|
| e-node | 演算子と、子のe-classの組 | `MIR::EGraph::ENode` |
| e-class | 同値と分かった e-node の集合 | `EClass`、`Graph#class_nodes` |
| hashcons | 同じe-nodeを1つにまとめる表 | `Graph` の `@memo` |
| union / rebuild | e-classの併合と、合同閉包の遅延回復 | `Graph#union`・`Graph#rebuild`(明示的worklist) |
| 書換規則 | 同値な式の対(`a + b = b + a` など12個) | `Rules::ALL`、`Rewriter`(1ラウンド=一致の収集→適用→rebuild) |
| 抽出 | 最小コストの式を選ぶ | `Extractor`(重み: const 1, add 1, sub 1, mul 2, 葉 0) |
| 領域 | e-graphで扱う式(Int定数・加減乗・葉) | `Region`(領域外は葉。除算・比較・呼出しは入らない) |
| 書き戻し | 命令数の重み付き和が**真に減る**ときだけ置換 | `BlockRewriter`・`Pass` |
| 上限 | ノード数・ラウンド数・時間 | `Limits`、`Outcome`(打切りは理由つきの探索終了) |

比較の道具は `bench/egraph_compare.rb`(開発道具。言語本体の `lib/` は変えていない)。

## 実行コマンドと期待出力

```
$ ruby -Ilib bench/egraph_compare.rb examples/egraph.lm
重み(仮値): const 1, leaf 0, add 1, sub 1, mul 2
上限: nodes 2000, iterations 8, time 1000 ms

function  before  base  egraph  verdict  count(before/base/egraph)
scale     5       5     0       smaller  5/5/1
shift     4       4     2       smaller  5/5/3
cancel    3       3     1       smaller  5/5/1
guard     6       6     1       smaller  9/9/5
main      9       9     9       same     13/13/13

function  block  nodes  rounds  applications  stop
scale     bb0    9      4       18            saturated
shift     bb0    16     4       10            saturated
cancel    bb0    6      3       2             saturated
guard     bb0    10     4       18            saturated
main      bb0    60     6       53            saturated
実行時間: 未計測(--time で計測する。この表から速度の優劣は主張しない)
```

- `before` = SSA構築直後、`base` = 基準最適化後、`egraph` = 基準+e-graph後の、領域の命令の重み付き和。`count` は全命令数。
- **小さくなった例**: `scale`(`x * 1 + 0` → `x`)、`shift`、`cancel`(`(x + y) - (y + x)` → 0)、`guard`(除算の前後の式だけ)。
- **小さくならなかった例**: `main`(呼出しだけで領域がほぼ無い)。`examples/egraph_compare.lm` の `plain`(`x + y`)と `known`(`2 + 3 * 4`。基準がすでに畳んだ)も同じ。同じ例の `folded_chain`(`((x + 1) + 2) + 3` → `6 + x`、コスト 6 → 2)は小さくなる。
- 表の `nodes` `rounds` `applications` は、基準最適化後の各ブロックを `Pass` と同じ手順で探索し直した値(`Pass` の書き戻しはしない)。
- 実行時間を測るとき: `--time --runs 31 --warmup 5`(ADR 0038)。出力はホスト環境・Ruby版・反復数・ウォームアップ・中央値・最小・最大・標準偏差を含む。

## 意図的な失敗例(上限による打切り)

ラウンド数を1にして、探索を途中で止める。誤コンパイルではなく「まだ調べていない」だけで、書き戻しは正しい等式だけを使う。

```
$ ruby -Ilib bench/egraph_compare.rb examples/egraph.lm --max-iterations 1
...
function  before  base  egraph  verdict  count(before/base/egraph)
scale     5       5     0       smaller  5/5/1
shift     4       4     4       same     5/5/5
cancel    3       3     2       smaller  5/5/4
guard     6       6     1       smaller  9/9/5
main      9       9     9       same     13/13/13

function  block  nodes  rounds  applications  stop
scale     bb0    7      1       4             iteration_limit
shift     bb0    9      1       3             iteration_limit
cancel    bb0    5      1       1             iteration_limit
guard     bb0    8      1       4             iteration_limit
main      bb0    20     1       5             iteration_limit
```

`scale` は1ラウンドで足りたが、`shift` は結合律と定数畳み込みの2段が要るので、1ラウンドでは `4` のまま(改善なし)。`cancel` は `1` まで届かず `2`。`--max-nodes 12` ではノード数の上限(`node_limit`)で、`main` は探索が始まる前に止まる。上限の既定値(ノード2000・ラウンド8・1秒)は教材用の仮値で、調整した値ではない。

## 差分テスト(正しさの検査と、その限界)

`test/unit/egraph_compare_differential_m9_test.rb`: 参照評価器・非最適化VM・非最適化MIRインタプリタ・基準最適化・基準+e-graph(既定と、上限を絞った2設定)のVMとMIRインタプリタで、値とtrap(code・メッセージ・Span)を比べる。固定seed(30)のランダムなInt式と、燃料上限つき。**ランダム比較は正しさの証明ではない**。一致は、試した入力で違いが見つからなかったことを示すだけ。

## 制約と次の発展

- 領域は小さい純粋Int領域(加減乗)だけ。除算・比較・phi・呼出し・制御フローは入れていない。入れる場合は新しい研究カードとADRが要る(R002 第6節(d))。
- 重みは仮値。**実行速度の最適性は主張しない**。計測した範囲では、e-graph付きの最適化は基準より時間がかかる(R002 第9節の数値。1台・1つのRuby版)。生成コードの実行速度の比較はしていない。
- 上限は実務上の安全弁で、**停止性の保証ではない**(R4は停止性を論じるが抄録のみ確認。本実装は上限で止めるだけ)。
- 既定の上限でも、ランダムな大きめの式では `node_limit` に当たる(R002 第9節)。
- 時間の上限は壁時計(単調時計)に依るので、打切りの有無は実行ごとに変わりうる(ADR 0038)。
- 採否の判定(採用・保留・不採用とその理由)は ADR 0037 と R002 第10節。教材は、判定が人間の承認待ちであることを含めて読む。
- 次の発展: コスト抽出での共有の扱い(DAGコスト)、ブロックまたぎ、e-class analysis、egglog相当(Datalog統合。範囲外)。
