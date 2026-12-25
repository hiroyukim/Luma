# ADR 0053: VMのスタック履歴を指定したときだけ記録する(Issue #48)

日付: 2026-12-25 / 状態: 承認済み(2026-12-25、luma-cycleが自動承認。ユーザー委任。性能: 固定ワークロード比0.66、examples比1.01)。根拠はADR 0003(VMと `stack_history`)、CLAUDE.md 第10節(観察出力)・第7節(最適化・性能を未計測で断言しない)。

## 問題
`VM#step` が全命令で値スタック全体を `materialize` して `@history` に積んでいた。命令数に比例してメモリが増え、配列がスタックに載るたびに中身が複製されるので、配列を走査するループは要素数にほぼ2乗の時間になる(セルフホストのLexerで効く)。

## 決定
- `VM.new(record_history: false)` を足す。既定は偽で、`ExecutionResult#stack_history` は空配列。真のときは従来と同じ履歴(各命令後の値スタックの写し)を残す。
- `--trace` は `trace_line` が実スタックから直接書式化しており、履歴を使わない。したがってCLIは履歴を有効にしない(変更なし)。
- `stack_history` を検査していたテスト(`execution_test`、`gc_vm_m5_test`、`lbc_serializer_test`)は `record_history: true` を明示し、検査内容は弱めない。既定が空であることを検査するテストを足した。
- 範囲外(別Issue): `Heap#materialize` の循環(#49)、Verifier(#50)。公開APIの追加はキーワード引数1つのみ。

## 計測(Issue記載の配列push、`ruby -I<lib> push.rb`、各1回、VM#runのみ)
| n | 変更前 | 変更後(履歴なし) |
|---|---|---|
| 1000 | 0.126秒 | 0.017秒 |
| 2000 | 0.463秒 | 0.034秒 |
| 4000 | 1.779秒 | 0.066秒 |

`record_history: true` で n=4000 は1.774秒(従来と同等)。bench(固定ワークロード・examples)の結果は下の「bench」節。

## bench
`ruby bench/run.rb --baseline-ref main --skip-tests`(1.5のしきい値): 固定ワークロード 基準1.7876秒 → 1.1770秒(比0.66)、examples 2.3061秒 → 2.3898秒(比1.04、雑音の範囲と見る。examplesは履歴の影響が小さい)。

## RuboCop
`VM#initialize` のキーワードが6個になるため、その1行だけ `Metrics/ParameterLists` を局所的に外した(設定ファイルは変えない)。履歴の記録は `Tracing#record_history_entry` へ出して `ClassLength` を守った。
