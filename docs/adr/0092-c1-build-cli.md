# ADR 0092: C1 の `build` の入口(引数・終了コード・書出しの失敗の文言)(Issue #75、暫定)

日付: 2026-12-27 / 状態: 承認済み(2026-12-27、luma-cycleが自動承認。ユーザー委任)。根拠: ADR 0015(`build`/`exec`)、ADR 0068・0072・0073(読込み失敗の文言)・0074(`host_exit`)、ADR 0088、`lib/luma/cli/lbc_commands.rb`(C0 の `run_build`)。仕様(`docs/spec/`)は書き換えない。

## 決定
1. **引数は C0 と同じ規則**(C0 の `take_option("-o")`・`with_source` の順): 最初の `-o` とその次の値を取り除く(値が無ければ使い方のエラー `luma: build needs -o <program.lbc>` + USAGE、終了コード2)。残りから `--json` をすべて取り除く(`build` では意味を持たず、無視する)。残りがちょうど1つでなければ `luma: expected exactly one source path` + USAGE(2)。順序に依存する(`-o` の検査が先)。
2. **ソースの読込み失敗**は `tokens`・`ast` と同じ文面 `luma: cannot read PATH: 理由`(ADR 0073)、終了コード2。字句・構文・型検査・`main` の診断は stderr へ `PATH:行:列: error[CODE]: メッセージ`、終了コード2。**失敗したら出力のファイルを作らない**(`.lbc` の文字列を作り終えてから書く)。範囲外の構文は「未対応」(ADR 0088 決定1、終了コード2)。stdout には何も出さない。
3. **書出しの失敗**の文言を、C0 に合わせて `luma: cannot write PATH: 理由` にそろえた。理由は OS のメッセージだけ(`No such file or directory`、`Is a directory`、`Permission denied` など)。**C0 を変えた**: 従来は Ruby の例外のメッセージ(`No such file or directory @ rb_sysopen - /絶対パス`)で、C1 の Host(`host_open`)は Ruby が足す ` @ rb_sysopen - …` を付けない(ADR 0073 の読込み失敗と同じ理由)。C0 の `write_file` を `Host::FdErrors.system_message` に替えた(`lib/luma/cli/lbc_commands.rb`)。終了コードは2のまま。
4. **終了コード**: 成功0、使い方・読込み・診断・未対応・書出しの失敗は2(C1 は `host_exit(2)` で返す。ADR 0073・0074)。C1 の `build` に、trap の終了コード1はない(コンパイル中のバグは Luma の trap `LUMA-R…` として終了コード1になりうるが、入力の誤りではない)。
5. **埋め込むソースの識別は basename**(C0 の `project_relative`)。`require` が無いので、ソースは常に1つ。`.lbc` の `source` に `path`(basename)と `text`(本文)を入れる。絶対パス・cwd・指定の仕方(相対/絶対)に依存しない(spec 3節の2・5)。

## 未決・制約
- 出力先に、同じファイルを入力として渡すなど、読み書きが重なる場合の挙動は決めていない(C0 も同じ。先に全文を作ってから書く)。
- 書出しの途中で失敗した場合に、出力のファイルが部分的に残りうる(C0 の `File.write` も同じ)。
