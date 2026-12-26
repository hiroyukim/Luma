# ADR 0073: Host に `host_exit` を足す、読込み失敗の文言を C0 と C1 でそろえる(Issue #62、暫定)

日付: 2026-12-26 / 状態: 承認済み(2026-12-26、ユーザーが論点1は案A、論点2は案(i)で、ADR に記録するよう指示)。**暫定判断**として記録し、後から覆せる。**決定のみ。実装は含まない。** 実装は、決定後に起票する Issue で行う。

## 背景
Issue #62(SH2 の最初の単位)の受け入れ条件1は、C1 の `tokens|ast` の引数処理と読込み失敗の扱いが、C0 と同じ終了コード・文言になることを求める。`docs/spec/self_hosting.md` 7節も、SH2 の完了条件に、診断の終了コードの一致を挙げる。ADR 0072 で実装した C1 の入口は、次の2点で C0 と一致せず、#62 は部分完了で止まっている。

1. **終了コード。** C0 は、成功が 0、trap が 1、CLI の不正・コンパイルエラー・読込み失敗が 2。C1 は Host ABI に `exit` が無く(ADR 0065、`self_hosting.md` 6節)、`main` の `Err`(終了コード1)でしか、非0を返せない。さらに、`luma exec` が `main` の `Err` を `error: メッセージ` として stderr に出すので、`error: exit status N ...` の行が、末尾に付く。
2. **読込み失敗の文言。** C0 は `luma: cannot read PATH: <Ruby の SystemCallError のメッセージ>`。このメッセージには、Ruby 内部の ` @ rb_sysopen - PATH` が付く。C1 は Host(`lib/luma/host/fd_errors.rb`、ADR 0066)由来の `luma: cannot open PATH: No such file or directory` で、動詞と末尾が違う。Host 側は、Ruby が足す ` @ rb_sysopen - path` を、すでに付けない。

根拠: `self_hosting.md` 6節・7節、ADR 0065(Host ABI、`exit` を含めない)、ADR 0066(fd 操作の契約)、ADR 0072(C1 の入口と、未達の記録)。

## 決定

### 1. 終了コード: 案A `host_exit(code: Int)` を Host ABI に足す
- 名前と型: `host_exit(code: Int): Unit`。呼ぶと、プログラムの実行を、その場で終了し、`code` を終了コードにする。戻らない(戻り型は、戻らない関数を表す型が無いので、`Unit` と書く)。
- `code` の範囲は 0〜255。範囲外は trap にする(実装バグではなく、対象言語の trap)。
- **`defer` は走らせない**(Go の `os.Exit` と同じ)。標準出力・標準エラーは、書込みごとに Host へ渡す仕組みなので(ADR 0071)、Luma 側の `BufWriter` に残った分は、呼出し側が、`exit` の前に `flush` する。この責任は、教材に書く。
- fd の台帳(`Host::Resources`)の閉じ忘れの検査は、プログラムの通常終了と同じ扱いで、報告する。
- `main` の戻り値の規則は変えない(`Err` は `error: メッセージ` と終了コード1、`Unit`・`Ok` は終了0。ADR 0025)。`host_exit` は、`main` の外から、終了コードを選ぶ必要があるときだけ使う。C1 の入口 `compiler/main.lm` は、`Luma::Cli.run` が返す 0・2 を、`host_exit` で返す。非0の `Err` への変換は、やめる(`error: exit status N ...` の行も無くなる)。
- 実装の方針(Issue で具体化する): 新しい命令(`HOST_EXIT`)を1つ足す。`.lbc` の `format_version` は 1 のまま、互換追加(ADR 0066 と同じ)。Verifier、型検査、参照評価器と VM の一致(固定 seed、`--gc-stress`)、MIR 経路は対象外(H001)とする。
- `self_hosting.md` 6節の「含めない: `exit`」と、ADR 0065 の「削る: `exit`」を覆す。`self_hosting.md` の該当行の更新は、実装 Issue と同時に行う(承認済みの仕様の変更になるので、更新の際にユーザーに確認する)。

### 2. 読込み失敗の文言: 案(i) C0 を、Host と同じ文言にそろえる
- C0 の `luma: cannot read PATH: ...` から、Ruby 内部の ` @ rb_sysopen - ...` を除く。例: `luma: cannot read missing.lm: No such file or directory`。
- C1 も同じ文言にする(動詞は `read`)。C1 の `cannot open` は、`cannot read` に直す。
- 終了コードは、C0 も C1 も 2(`host_exit(2)` で出す)。
- Ruby の内部表現を、利用者に出さない(CLAUDE.md 第8節)。C1 に、Ruby の文言を真似させる案(ii)は、採らない。
- 影響を受ける既存テスト(期待値の確認と更新が必要): `test/unit/stdlib_host_m7_test.rb`、`test/unit/io_error_convert_m7_test.rb`、`test/unit/stdlib_io_fs_m7_test.rb`、`test/unit/read_line_text_test.rb`、`test/integration/read_line_text_cli_test.rb`、`test/integration/stdlib_cli_test.rb`、`test/integration/sh2_main_cli_test.rb`。検査の内容は弱めず、期待値の文言だけを更新する。

## 採らなかった案
- **案B: `main` の `Result[Int, Error]` の `Ok(n)` を終了コードにする。** ABI に命令を足さずに済む。しかし、いまは `Ok` の値を表示せず終了0にする規則(ADR 0025)と、`main: Int` の値を表示する規則が、変わる。既存の例と教材の意味が変わるので、採らなかった。
- **案C: SH2 の完了条件を、「成功と失敗の区別が一致」に緩める。** 仕様の書き換えになり、C2 と C3 の固定点の検査の信頼性が下がるので、採らなかった。
- **案(ii): C1 に、Ruby の `@ rb_sysopen` を含む文言を、真似させる。** Ruby の実装詳細を、固定化するので、採らなかった。

## 依存と未決のまま残る点
- **タスク実行中の `host_exit`。** M10(タスク・scope)の前に、子タスクの終了・キャンセル・子プロセスの回収との関係を決める。いまは、タスクが無いので、プログラム全体を、その場で終了する。
- **`defer` を走らせない点。** 後から、「`defer` を走らせてから終了」に、変えることもできる。変える場合は、新しい ADR で上書きする。
- `self_hosting.md` 10節の未決(フィールド書込み #33、型パラメータ制約 #36、既定メソッド・継承 #37、保留中の値のタスク間共有)には、触れない。

## 決定後に起票する実装 Issue(案。まだ起票しない)
1. `host_exit` の実装(命令、Verifier、型検査、評価器・VM の一致、`--gc-stress`、`.lbc` の往復、教材)。`self_hosting.md` 6節の更新を含む。
2. C0 の読込み失敗の文言の修正(`cli.rb`)と、影響する既存テストの期待値の更新。C1 の `cannot read` への修正。
3. #62 の受け入れ条件1の完了: `compiler/main.lm` を `host_exit` に切り替え、終了コード2と読込み失敗の文言のテストを足す。完了したら、#62 をクローズし、#63・#64 に進む。

## 影響
- SH2 の #62 が完了できる。#63〜#67 が着手できる。
- C1 が、C0 と同じ終了コード(0・1・2)を出せる。SH3 で `run` の trap(1)と、コンパイルエラー(2)を区別する場面でも使える。
- Host ABI の操作は、`host_open`・`host_read`・`host_write`・`host_close`・`host_args`・`host_take_error_message`・`host_take_bytes` に、`host_exit` が加わる(8個)。
- C0 の読込み失敗の文言が変わる(Ruby の内部表現が消える)。
