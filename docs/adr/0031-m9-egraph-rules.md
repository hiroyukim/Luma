# ADR 0031: M9 e-graph書換規則・コスト抽出・SSAとの往復(Issue #29)

日付: 2026-12-25 / 状態: 承認済み(2026-12-25、luma-cycleが自動承認。ユーザー委任)。根拠は設計書6節(コストは命令数の簡単な重み付き和、最適化ログ、速度の最適性を主張しない)、12節 M9、CLAUDE.md 第7・9節。前提は [ADR 0028](0028-m8-ssa-opt.md)(`Optimizer::LogEntry`)、[ADR 0029](0029-m9-egraph-base.md)(e-graph基盤)。CLIとログの書式は [ADR 0032](0032-m9-egraph-cli.md)。

## 範囲
`lib/luma/mir/egraph/` に、書換規則(`Rules`・`Rewriter`)、コスト抽出(`Extractor`)、SSAの1ブロックの純粋Int領域の取り出しと書き戻し(`Region`・`Emission`・`BlockRewriter`・`Pass`)を足す。範囲外: 除算・剰余・比較・分岐・呼出しを含む領域、関数をまたぐ最適化、比較・ベンチ・差分の網羅(別Issue)、速度改善の主張。

## 受け入れ条件との対応
| 受け入れ条件 | 満たし方 |
|---|---|
| 規則は小さな固定集合、名前と前提 | `Rules::ALL` の12個。`Rule(name, premise)`。任意精度Intの等式なので、テストは巨大な定数と固定seedのランダム項で値の一致を確かめる |
| 純粋Int領域。領域外は葉。評価順・副作用・trapを保存 | `Region`。Int定数と add/sub/mul の `Binary` だけが領域。その他(Param・Phi・Call・div/rem・比較・文字列・別ブロックの値)は葉。領域外の命令の並びは変えない |
| 抽出と書き戻し、検証 | `Extractor`(重み付き和、同点は決定的)、`Emission`・`BlockRewriter`。`Optimizer` が書き戻し後に `Verifier` を通す |
| ログ | `RegionLog`。既存 `LogEntry`(pass="egraph")。打切り理由は `MESSAGES` の既存文言 |
| CLI・例 | ADR 0032、`examples/egraph.lm` |

## 暫定判断(目立たせる)
1. **規則の集合(12個)。** comm-add, comm-mul, assoc-add, assoc-mul(左結合を右結合へ。可換と合わせて他の括弧付けに到達する)、add-zero, sub-zero, mul-one, mul-zero, sub-self, fold-add, fold-sub, fold-mul。`0 - x`、`(a + b) - b` などは入れていない(`Unary neg` や部分項の差が要り、範囲を超える)。`x * 0 → 0` は、`x` が純粋な領域の値で、捨ててもtrapも副作用も変わらないことが前提(領域にtrapする演算が無いので成り立つ)。
2. **領域はブロック内。** 関数内の各ブロックを独立に扱う。領域のroot(領域の外から使われる値、phi・終端・別ブロックの使用を含む)だけを書き換え後も定義する。別ブロックの `Const` は、定数として畳まず葉として扱う(基本最適化の畳み込みが先に走る)。
3. **「生きている」命令だけが領域。** 結果が使われない純粋命令は領域に入れず、そのまま残す(消すのは基本最適化)。
4. **コストの重み(仮値)。** const 1、add 1、sub 1、mul 2、葉(既存の値)0。「命令数の簡単な重み付き和」の最小例で、実測に基づく値ではなく、**実行速度の最適性は主張しない**。抽出時のコストは木としての和(共有を数えない)。そのため、書き戻しは、実際に置く命令の重み付き和が元の領域より**真に小さい**ときだけ行う。同点・悪化では元のままにする。
5. **同点の決め方。** 項の表示文字列(120文字で切り詰め)の辞書順。e-class IDや挿入順に依らない。例: `x + 2 + 3` は `(5 + v0)`(`'5' < 'v'` のため)になる。
6. **使える葉の制約。** 同じブロックで、rootより後に定義される値を、そのrootの項に使わない(`Extractor` の `available`)。現在の規則では、葉を増やす等式が無いので滅多に働かないが、規則を足したときの安全装置として入れている。
7. **同じ値のroot。** 同じe-classのrootは、先に置いた値への別名にして、後のroot命令を削除する(CSE。`Operands.replace_in` で使用を置換する)。
8. **上限。** `Limits` の3つをそのまま使う。ノード数・時間はe-graph側、反復数は「規則適用ラウンド数」にも使う(1ラウンド=全e-nodeの一致収集→適用→rebuild)。`Pass` の既定は ノード2,000・ラウンド8・1秒(教材用の仮値)。ラウンド上限は、上限に達した時点で飽和を確かめていないので、ちょうど飽和したラウンドでも `iteration_limit` と報告しうる(保守側)。領域のe-graphを上限内で作れなければ、そのブロックは元のまま(ログに `search-stopped`)。打切り後の抽出は、併合済みの(正しい)等式だけを使うので、結果は正しい。
9. **ラウンドの意味。** 一致は、ラウンド開始時の写し(`Snapshot`)から全て集めてから適用する。適用順序が結果に影響しないようにするため。
10. **未対応(記録)。** 領域をブロックまたぎ・関数またぎに広げること、定数を外部の `Const` から伝播すること、e-class analysis、コストの共有の扱い(DAGコスト)、他の命令種(neg・比較・除算)。

## 採否ゲートとの関係
ADR 0029 の採否ゲートに沿って、差分テスト(参照評価器・非最適化MIR・基本最適化・e-graphのVMとMIRインタプリタ、固定seed)を `test/unit/egraph_differential_m9_test.rb` に置いた。重み付き命令数の比較は `examples/egraph.lm` で `--opt` と `--egraph` を並べて観察できる。**ゲートの判定(採用・不採用)はまだ行わない**(比較・ベンチは別Issue)。ランダム比較は正しさの証明ではない。

## 観察出力の例
`luma ir examples/egraph.lm --egraph`(抜粋)。

```
function shift#s1(x#s6: Int) -> Int [ssa]
  bb0 (entry):
    v0 = param x#s6 : Int
    v5 = const 5 : Int
    v4 = add v5, v0 : Int
    return v4
...
[egraph] shift assoc-add
  before: ((v0 + 2) + 3)
  after:  (v0 + (2 + 3))
  reason: (a + b) + c = a + (b + c)(整数の加算は結合的。...) [3 applications; the first is shown]
[egraph] shift fold-add
  before: (2 + 3)
  after:  5
  reason: 両辺が定数: c1 + c2 を計算した定数に置き換える
[egraph] shift extract
  before: v4 = ((v0 + 2) + 3)
  after:  v4 = (5 + v0)
  reason: region cost 4 -> 2 (const 1, leaf 0, add 1, sub 1, mul 2); saturated, 10 rule applications in 4 rounds
```
