# ADR 0029: M9 e-graph基盤(Issue #28)

日付: 2026-12-25 / 状態: 承認済み(2026-12-25、luma-cycleが自動承認。ユーザー委任。性能: 固定ワークロード比1.00、examples比1.02)。根拠は設計書6節(e-graphの最初の対象・上限・打切り)、12節 M9、14節(研究ゲート)、CLAUDE.md 第7・9節。前提は [ADR 0028](0028-m8-ssa-opt.md)。研究記録は [R002](../research/R002-egraph.md)。

## 範囲
最適化パイプラインとは独立の、小さい純粋Int領域のe-graph基盤だけ(`lib/luma/mir/egraph/`)。書換規則・コスト抽出・MIR接続・CLIは別Issue。

## 受け入れ条件との対応
| 受け入れ条件 | 満たし方 |
|---|---|
| 研究記録 | `docs/research/R002-egraph.md`。R2〜R4は**抄録のみ**確認と明記 |
| 採否ゲートの事前基準 | 下記「採否ゲート」とR002第6節 |
| e-node・e-class・union-find・hashcons・rebuild(明示的worklist) | `ENode`、`EClass`、`UnionFind`(繰り返しのfind)、`Graph`(`@memo`=hashcons、`rebuild`のworklist) |
| 上限(ノード数・反復数・時間、Host時計) | `Limits`、`Outcome`。時計は `Host::Clock` 互換(`monotonic_ns`)を注入。テストは偽時計 |
| 対象はInt定数・SSA値の葉・加減乗のみ | `add_const`(Integerのみ)、`add_leaf`、`add_op`(add/sub/mulのみ)。他は `UnsupportedNode` |
| 単体テスト | `test/unit/egraph_base_m9_test.rb` |

## 暫定判断(目立たせる)
1. **名前空間と読込み。** `Luma::MIR::EGraph`。`lib/luma/mir.rb` は他Issue(#31)と衝突しうるため編集せず、`require "luma/mir/egraph"` で独立に読む。`luma.rb` の通常入口への接続は、MIR接続のIssueで行う。
2. **反復の定義。** 1反復 = rebuild の worklist 1回分の走査(待ち行列に積まれたe-classを全て修復する1周)。上限は `rebuild` 1回ごとに数える。書換規則の適用ラウンドは本Issueに存在しない。
3. **ノード数の定義。** hashconsに登録されたe-nodeの数(`node_count`)。`rebuild` の正準化で重複e-nodeが統合されると減りうる。上限判定は新規e-nodeの追加時だけ(既存e-nodeの参照は上限後も同じIDを返す)。
4. **打切り。** `add_*` は上限超過で `nil` を返し、以後の追加は全て `nil`(`stop_reason` に理由)。`rebuild` は上限で `Outcome(status: :stopped, reason:)` を返し、`congruent?` が false のまま残る(その間 `equivalent?` は不完全な同値関係を返す。呼び出し側は `Outcome` を確認する)。時間は「構築時からの経過」が上限を超えたとき(超過のみ。ちょうどは許す)。例外は使わない。
5. **葉の識別子。** `add_leaf` は任意のハッシュ可能な値(将来はMIRの `ValueId`)を取る。MIRの値との対応付けは接続Issueで決める。
6. **定数。** Rubyの `Integer`(任意精度)のみ。BoolやFloatは `UnsupportedNode`。
7. **診断code。** 新規codeは追加しない(利用者向けの診断を出さない内部基盤のため)。
8. **既定の上限値**(ノード10,000・反復1,000・1秒)は教材用の仮値。根拠のある調整値ではない。
9. **repairの手順。** eggの実装は読んでいない。抄録の概念(合同閉包の遅延回復)と一般的な合同閉包から独立に組んだ。正しさは素朴な合同閉包との一致(固定seed)で検査するが、証明ではない。

## 採否ゲート(事前基準。詳細はR002第6節)
後続Issueで規則・抽出を足した後、基準の最適化器(M8)と比較する。指標: 重み付き命令数、参照/非最適化VM/最適化VMの値とtrapの一致(固定seedの差分テスト)、探索ノード数・反復数・経過時間。不採用条件: 差分不一致がe-graph由来、重み付き命令数が一件も改善しない、上限に頻繁に当たり実用にならない、対象外の演算を入れないと例が作れない。基準・重みは結果を見てから変えない。

## 未決・今回やらないこと
書換規則、コスト抽出、e-class analysis、MIRとの接続、CLI(`luma egraph` 等)、教材(`docs/lessons/m9-egraph.md` は最後のM9 Issue)、性能計測、egglog相当。
