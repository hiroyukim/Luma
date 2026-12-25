# ADR 0067: luma exec / run への引数の受け渡し(`--` の後)(Issue #59、SH0、ADR 0065 決定2の実装)

日付: 2026-12-25 / 状態: 承認済み(2026-12-25、luma-cycleが自動承認。ユーザー委任。テスト3037件・RuboCop指摘なし、性能: 固定ワークロード比1.02、examples比0.71。元の記述: 実装 Issue #59 の設計判断。後から覆せる)。`docs/spec/self_hosting.md`(v0.2)10節の未決事項2(`luma exec` の引数の詳細)のうち、Issue #59 の受け入れ条件が定める範囲だけを実装する。他の未決項目(構造体のフィールド書込み、型パラメータ制約、既定メソッド、閉じた後の `read`・`write`、保留中の値のタスク間の共有)は確定していない。

## 決定(Issue #59 の受け入れ条件の通り)
- `luma exec prog.lbc -- a b` の `--` の後ろが、`host_args()` の値(`["a", "b"]`)。プログラム名は含めない。`--` が無ければ空の配列。
- 最初の `--` で分ける。その後ろは、`--` や `-` で始まる値も含めて、CLIのオプションとして解釈しない(`--trace` などは `--` の前だけで効く)。
- 引数は `String`(UTF-8)。UTF-8として不正なバイト列は、新しい診断 `LUMA-C001`(区分 CLI)をstderrへ出し、終了コード2。プログラムは実行しない。位置は無い(コマンドライン引数にSpanは無い)ので、`error[LUMA-C001]: argument N after '--' is not valid UTF-8`(N は1始まり)。

## 暫定判断(この ADR で決めたこと)
1. **`luma run` にも同じ規則を適用する**(`luma run prog.lm -- a b`)。理由: 開発時に `build` なしで試せ、`run` と `exec` の結果が一致するという既存の約束(設計書10節)を保てる。同じテストを両方に付けた。
2. **診断codeの区分 `C`(CLI)を新設**: `LUMA-C001`。既存の区分(L・P・T・R・V・M・W・H)に、CLI入力の誤りを入れる場所が無いため。使い方の誤り(`usage`)は従来どおりcode無しで終了コード2のまま。
3. **不正UTF-8の検査は `--` の後ろだけ**。実行前(ファイルを読む前)に行い、最初の不正な引数の番号だけを報告する。ロケールがUTF-8でなくても、バイト列を UTF-8 として検査する(Rubyの `ARGV` の文字コード指定に依存しない)。
4. **`build`・`disasm` など他のコマンドへの `--` は対象外**(従来どおり使い方の誤り)。MIR経路(`run --via mir` など)は `host_args` を使うプログラムが `LUMA-H001` のままなので、引数を渡す対象外。
5. 引数は凍結した文字列として `Host::Fds.new(args:)` へ渡す(ADR 0066 の注入口をそのまま使う)。

## 影響
- 変更: `lib/luma/cli.rb`(USAGE、`@program_args`)、`lib/luma/cli/execution.rb`(`take_program_args`)、`lbc_commands.rb`(`run_exec`)、`compilation.rb`(`run_command`)。テスト: `test/integration/exec_args_cli_test.rb`。
- `docs/diagnostics.md` に `LUMA-C001` を追記。README の機能表、教材 `docs/lessons/sh0-host-fd.md` を更新。
