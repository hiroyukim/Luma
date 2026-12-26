# ADR 0074: `host_exit` の実装の判断(Issue #69、暫定)

日付: 2026-12-26 / 状態: 承認済み(2026-12-26、luma-cycleが自動承認。ユーザー委任。Issue #69 の実装時の設計判断。後から覆せる)。根拠: ADR 0073 決定1(`host_exit(code: Int): Unit`、範囲 0〜255、`defer` を走らせない)、ADR 0066(fd 命令の追加方法)。ADR 0073 は書き換えない。

## ADR 0073 に無く、この実装で決めたこと
1. **範囲外の trap の診断 code は `LUMA-R008`**(新設)。メッセージは `host_exit code N is out of range (0..255)`、位置は呼出し式。ADR 0073 は「trap にする」までしか決めていない。
2. **終了の伝え方**: 新しい Ruby の例外 `Luma::ProgramExit`(`Trap` を継承しない)を投げ、呼出し境界(参照評価器の `evaluate`、VM の `run`)で `ExecutionResult#exit_code` に変換する。`Trap` を継承しないので、`defer` を走らせる巻き戻しの対象にならない(= `defer` を走らせない、ADR 0073 の通り)。`ExecutionResult` に `exit_code` と `exited?` を足した。値(`value`)は `nil`。
3. **CLI**: `run`・`exec` は、`exited?` なら `exit_code` をそのまま終了コードにし、`main` の値の表示・`error:` 行は出さない。`--trace` のときの終了の行は足していない。
4. **命令は `HOST_EXIT` 1つ**(オペランド無し、スタック: Int → Unit)。Verifier は V012(型違い)・V003(スタック不足)・V002(オペランド有り)。`.lbc` の `format_version` は 1 のまま。MIR 経路は対象外(H001)。
5. **fd の台帳**: 終了時に自動では閉じない・検査もしない。通常終了と同じく、`Host::Fds#open_handles` に残り、呼出し側(テスト)が検査する。

## 未決のまま(ADR 0073 の通り。決めない)
- タスク実行中の `host_exit`(M10 の前に決める)。いまはタスクが無いので、プログラム全体をその場で終了する。
- `defer` を走らせない点を変えるか。
- MIR インタプリタ・`luma ir` 経路。

## 更新が必要な仕様(人の確認の後。この Issue では `docs/spec/` を編集していない)
- `docs/spec/self_hosting.md` 6節の「含めない: `exit`」の行と、7節の SH2 の記述。ADR 0065 の「削る: `exit`」は ADR 0073 が覆している。

## 影響
- 変更: `builtins.rb`、`execution_result.rb`、`evaluator.rb`・`evaluator/statements.rb`、`vm.rb`・`vm/value_ops.rb`、`bytecode/verifier/{fd_effects,structure}.rb`、`cli/execution.rb`。
- `docs/diagnostics.md` に `LUMA-R008`。README の機能表、教材 `docs/lessons/sh2-host-exit.md`。
