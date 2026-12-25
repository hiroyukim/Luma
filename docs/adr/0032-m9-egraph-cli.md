# ADR 0032: M9 e-graphのOptimizer接続・CLI・ログ(Issue #29)

日付: 2026-12-25 / 状態: 承認済み(2026-12-25、luma-cycleが自動承認。ユーザー委任)。根拠は設計書6節(最適化の順序: 定数畳み込み → 到達不能削除 → コピー伝播 → 不要計算削除 → e-graph実験、最適化ログ)、10節(CLI)、12節 M9。前提は [ADR 0031](0031-m9-egraph-rules.md)。

## 暫定判断(目立たせる)
1. **順序。** `luma ir --egraph` と `--via egraph` は「SSA構築 → 基本最適化(固定点まで) → e-graph(1回) → 基本最適化(もう一度)」。e-graphだけの経路は作らない。理由: 設計書の順序どおり、e-graphは最後の実験段で、最初の基本最適化が定数を畳んだ後の式に効く。e-graphが作った定数(`x * 0 → 0`)や不要になった命令を、基本最適化の2回目が畳み・消す。
2. **接続口。** `MIR::Optimizer.new(egraph: EGraph::Pass.new)`。省略(nil)なら従来と同じ。`Optimizer#optimize` の入口だけを分け、基本最適化は `run_baseline` に移した(挙動は変えない)。e-graph後にも `Verifier` を通す。
3. **CLI。** `luma ir <src> --egraph`(`--opt` を含む。`--ssa`・`--opt` と併用なら `--egraph` が優先)と `luma run <src> --via egraph|egraph-interp`(バイトコード→VM | MIRインタプリタ)。既定の `luma run`・`luma ir`・`--ssa`・`--opt` は変えない(出力に e-graph の項目が出ないことをテストで確認)。使用法の文言と `unknown --via` のメッセージの選択肢一覧に egraph を足した(既存テスト `ssa_cli_m8_test.rb` の期待文字列を同期)。
4. **ログの書式。** 既存の `LogEntry`(pass="egraph"、関数、規則、before、after、reason)と `LogPrinter` をそのまま使う。項目: 規則ごと(`add-zero` など)、`extract`(root単位の before/after と、領域の重み付きコストの前後・重み・打切り理由・規則適用数・ラウンド数)、`search-stopped`(上限で書き換えなかった理由)。
   - 簡約する規則(単位元・零元・自己減算・定数畳み込み)は1件ずつ記録する。探索のための規則(comm-*・assoc-*)は、数が多く読みにくいので、規則ごとに最初の1件を例として、`[N applications; the first is shown]` の件数つきで1つにまとめる(提案: 全件を出す案は、1つの式で十数件になり読めなかったため不採用)。
   - 書き換えた領域(コストが真に減ったもの)だけ、適用した規則を記録する。探索したが採用しなかった領域は、上限に当たった場合のみ `search-stopped` を残す。
   - 記録される規則は「探索中に適用された規則」で、最終結果に使われたものとは限らない(出所の追跡は未実装)。
5. **診断code。** 新規codeなし(`docs/diagnostics.md` に注記)。
6. **性能。** 計測していない。速度改善・最適性は主張しない。`luma ir --egraph` は上限(ノード2,000・ラウンド8・1秒/ブロック)で必ず終わる。

## 未実装・制約
- 時間の上限は実時計の `Host::Clock`(単調時計)で、出力は上限に当たるような大きい領域では実行ごとに変わりうる。通常の小さい領域は上限の遥か手前で飽和し、決定的。
- 教材 `docs/lessons/m9-egraph.md` は最後のM9 Issueで書く。
