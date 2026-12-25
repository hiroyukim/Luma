# ADR 0037: M9 e-graphと基準最適化の比較・差分テスト・採否判定(Issue #30)

日付: 2026-12-25 / 状態: 承認済み(2026-12-25、luma-cycleが自動承認。ユーザー委任)。根拠は設計書12節 M9(基準最適化と比較。規則・上限・適用理由を表示)、13節(差分: 参照評価器・非最適化VM・最適化VMの値とtrap比較)、14節(研究採用ゲート)、CLAUDE.md 第7・9・10節。前提は [ADR 0029](0029-m9-egraph-base.md)(採否ゲートの事前基準)、[ADR 0031](0031-m9-egraph-rules.md)・[ADR 0032](0032-m9-egraph-cli.md)。研究記録は [R002](../research/R002-egraph.md) 第9〜10節。計測方法は [ADR 0038](0038-m9-egraph-measurement.md)。

## 範囲
`lib/` は変更しない。比較の開発道具 `bench/egraph_compare.rb`、差分テスト、比較表のテスト、教材 `docs/lessons/m9-egraph.md`、研究記録の追記、例 `examples/egraph_compare.lm`。範囲外: Datalog統合、除算・制御フローを含む領域、停止性の保証、ネイティブ速度の主張。

## 受け入れ条件との対応
| 受け入れ条件 | 満たし方 |
|---|---|
| 差分テスト(4者の値・trapのcode・メッセージ・Span、固定seed、燃料上限) | `test/unit/egraph_compare_differential_m9_test.rb`。評価器・非最適化VM・非最適化MIRインタプリタ・基準(VM・インタプリタ)・基準+e-graph(既定・`max_nodes 6`・`max_iterations 1`のVM・インタプリタ)。seed 30・300。燃料 200,000 |
| 比較表(命令数の重み付き和の前後、ノード数・反復数・打切り理由。小さくした例・しなかった例・打切りの例) | `EGraphCompare.analyze`・`format_report`、`test/unit/egraph_compare_m9_test.rb` |
| 実行時間 | ADR 0038。計測した(環境・Ruby版・seed・反復数・ウォームアップ・中央値・ばらつき)。生成コードの速度は未計測 |
| 研究記録と採否 | R002 第9〜10節 |
| 教材 | `docs/lessons/m9-egraph.md`。観察出力は `test/integration/egraph_lesson_m9_test.rb` で実際の出力と一致を検査 |

## 暫定判断(目立たせる)
1. **比較の単位は関数。** 重み付き和は領域(Int定数・加減乗)の命令だけを、ADR 0031の重み(const 1, add 1, sub 1, mul 2。その他0)で数える。重みは結果を見て変えていない。全命令数(`count`)も併記する。
2. **探索の統計は再探索の値。** `nodes`・`rounds`・`applications`・停止理由は、基準最適化後の各ブロックに `Pass` と同じ手順(領域→e-graph構築→`Rewriter#saturate`)を行って得る。`BlockRewriter` の非公開の構築手順(約15行)の写しなので、`lib/` を変えずに済むが、手順が変わったら追従が要る(`shift` のログの「4 rounds」「10 rule applications」との一致をテストで検査)。`Pass` 内の統計を公開APIにする案は、`lib/` を変える別Issueにする。
3. **差分の構成。** 打切りの経路を検査するため、既定の上限に加えて探索を絞った2設定を並べる。打切りが実際に起きていることもテストで確認する(`test_tight_limits_actually_cut_off_the_search_on_the_random_programs`)。ランダム比較は正しさの証明ではない。
4. **新しい例 `examples/egraph_compare.lm`。** 「小さくならなかった例」(`plain`・`known`)と、基準では畳めない連鎖(`folded_chain`)を、1ファイルにまとめた。Issueの「触る範囲」に `examples/` は無いが、「`examples/egraph.lm` 他」の「他」にあたる最小の追加と解釈した。
5. **採否の判定(R002 第10節)。** 採用(実験として、小さい純粋Int領域に限る)、保留(速度・重みの妥当性・大きい式での打切り・DAGコスト・ブロックまたぎ)、不採用(範囲外のegglog相当・除算や制御フロー)。最適化時間は基準の約14〜15倍で、速度優位は主張しない。**この判定の承認は人間が行う。**
6. **CLIの既定は変えない。** 採用でも `luma run`/`luma ir` の既定にはe-graphを接続しない(`--egraph`/`--via egraph` の選択式のまま)。
7. **ADRの承認提案。** ADR 0029 は mainで承認済み。本Issueの結果を踏まえた承認提案の対象は、暫定のままの [ADR 0031](0031-m9-egraph-rules.md)・[ADR 0032](0032-m9-egraph-cli.md)・本ADR 0037・[ADR 0038](0038-m9-egraph-measurement.md)。承認は人間が行い、状態の行を更新する。
8. **代替実験は未実施。** 不採用時の代替(基準に結合律の定数集約を足す案)はR002に案として記し、実装していない。

## 未決・今回やらないこと
Datalog統合、除算・制御フロー、DAGコスト、ブロックまたぎ、重みの根拠づけ、生成コードの実行速度の計測、CIでの比較の自動実行。
