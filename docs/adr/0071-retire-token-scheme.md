# ADR 0071: Std::IO.puts の fd 1 への置換と、札方式・host_write_line・Host::Console・Host::TextFiles の廃止(Issue #61 の単位3、SH1、暫定)

日付: 2026-12-25 / 状態: 承認済み(2026-12-25、luma-cycleが自動承認。ユーザー委任。テスト3084件・RuboCop指摘なし、性能: 固定ワークロード比0.96、examples比1.00)。実装 Issue #61 の設計判断。ADR 0065 決定3、ADR 0069・0070 の続き。**ADR 0025 の判断5(札方式の組込み・`host_write_line`)・判断6(`Host::Console`・`Host::TextFiles`・札)・判断9(CLI が `Console`・`TextFiles` を VM に渡す)を、このADRが上書きする。** `docs/spec/self_hosting.md`(v0.2)の10節の未決事項(フィールド書込み、型パラメータ制約、既定メソッド、保留中の値のタスク間共有)は確定していない(このADRも触れない)。

## 範囲
- 実装した: (a) `Std::IO.puts` を、fd 1(標準出力)への `host_write` で書く実装へ置換。(b) 札方式の組込み `host_read_text`・`host_take_text`・`host_error_message`、`host_write_line`、命令 `HOST_WRITE`・`HOST_READ`・`HOST_TAKE`・`HOST_ERROR`、`Builtins::STREAM_OPCODES`・`Builtins.apply_stream`、`Host::Console`、`Host::TextFiles` の廃止。(c) 既存テストの新しい経路への移行。
- これで Issue #61 の受け入れ条件(`copy`・`BufReader[R]` など範囲外を除く)は完了。

## 暫定判断(後から覆せる。報告で目立たせる)
1. **`puts` は本文と LF を1つの `Bytes`(`to_bytes("#{value}\n")`)にして、`host_write(1, ...)` で書く。** 出力の形(本文の後に必ず1つの LF。本文が LF で終わっても足す。ADR 0025 判断6)は従来と同じ。Host への書込みは、受け付ける限り1回(従来の `Console#puts` は1回の `write`)。
2. **`puts` は `File` 型・`Std::File.write_all` を使わず、`stdlib/io.lm` の中で `host_write` を直接反復する。** `std/file` は `std/io` の `Reader`・`Writer`・`Closer` を使うため、`std/io` が `std/file` を `require` すると循環する(T050)。また `require "std/io"` だけで `File`・`BufWriter`・`Progress` が予約名になり、既存の利用者のプログラム(`puts` だけを使うもの)が名前の衝突(T005)で壊れうる。反復のロジック(進捗0で止める)は `Std::File.drive` と同じ考え方を数行で書いた。`Std::IO` を Reader/Writer の上に載せ直すのは #36(型パラメータ制約)の後。
3. **部分書込みは残りを反復する。進捗0(`0` が返る)と失敗(負の値)は、そこで書込みを打ち切り、`puts` は `Unit` を返して実行を続ける。** 失敗は値として呼び手へ返せない(`puts` の戻りは `Unit`、ADR 0025 判断4)ので、捨てる。**従来の挙動からの変更**: 従来は `Console#puts` が `IO#write` の例外(閉じた標準出力・`EPIPE`)をそのまま漏らし、Ruby の例外で異常終了した(実装バグと対象言語の失敗の混同。CLAUDE.md第6節)。今は、閉じた標準出力・壊れたパイプでも、プログラムは続き(終了コードは `main` の結果どおり)、メッセージは保留中のエラーとして Host に残る(次の fd 操作が捨てる。ADR 0065 決定1)。標準出力への書込みの失敗を `Err` や trap にするかは未決(別の判断)。
4. **標準出力・標準エラーの分離は変わらない。** `puts` は fd 1、診断・`main` の `Err` は CLI が `@stderr` へ(`Host::Fds` の fd 2 は、Luma のプログラムが `host_write(2, ...)` で書ける)。CLI は `Host::Fds.new(stdout: @stdout, stderr: @stderr, ...)` を渡す(従来から)。`main` の値の表示(`Int` の結果)も同じ `@stdout`。
5. **標準出力の flush。** `Host::Fds#write` は、標準入出力(fd 0・1・2)への書込みごとに `flush` を呼ぶ(ADR 0066)。従来の `Console` は flush しなかった。出力の内容・順序は同じ(同じ IO への書込み)で、実 OS では 1行ごとの `flush` が入る。性能は報告で計測(固定ワークロードとの比較)。
6. **廃止の移行手順(ADR 0065 決定3の最後の段階)。** (1) 単位1・2で、`File`・`read_all`・`write_all`・`read_line` と `read_text` の fd 経由を先に作った(ADR 0069・0070)。(2) 単位3(このADR)で、呼び手がいなくなった札方式・`host_write_line` を一度に削除する(部分的に残さない)。(3) 組込みの表(`Builtins::FUNCTIONS`)から名前が消えるので、利用者のコードが `host_write_line(...)` などを呼ぶと、型検査が未定義の関数として拒否する(呼出しの位置)。(4) 命令 `HOST_WRITE`・`HOST_READ`・`HOST_TAKE`・`HOST_ERROR` を Verifier の表から削除したので、これらを含む `.lbc` は `LUMA-V001`(未知のopcode)で拒否する。`format_version` は 1 のまま(ADR 0015)。この形式を使う `.lbc` が配布されている事実は無い(リポジトリ内の `.lbc` は実行のたびに作る)。(5) `Evaluator.new`・`VM.new` の `console:`・`text_files:` キーワードを廃止(標準入出力・ファイルは `fds:` だけ)。(6) `lib/luma/host/console.rb`・`lib/luma/host/text_files.rb` を削除。
7. **診断。** 新しい診断codeは作らない(`docs/diagnostics.md` の最新番号を確認、変更なし)。MIR経路の `LUMA-H001`(`luma run --via mir examples/lines/main.lm` など)は、`puts`(`stdlib/io.lm`)の中で最初に未対応と分かるものが、組込み `host_write_line` の呼出しから、`bytes = to_bytes(...)` の `Bytes` 型(`type Bytes is not supported by the HIR/MIR pipeline yet`)に変わったので、メッセージが変わる(未対応であること自体、位置のファイル `stdlib/io.lm` は同じ。行・列は変わる)。

## 既存テストの移行(検査内容を弱めない。変更理由)
- `test/unit/stdlib_host_m7_test.rb`: `Host::Console`・`Host::TextFiles` を直接叩く検査(行を1つの改行つきで書く、本文を UTF-8 で返す、存在しないファイルはOSのメッセージつきの失敗、不正な UTF-8 は失敗、空ファイルは空の本文、Host 以外のファイル系に触れない)を、同じ観察を `puts`・`Std::FS.read_text` 経由の出力で検査する形に移した(窓口の型そのものが無くなったため)。メッセージ(`cannot read /none.txt: No such file or directory`、`cannot read /bad.bin: not valid UTF-8`)は同じ。
- `test/stdlib_programs.rb`・`test/file_type_helpers.rb`: 偽の標準出力を、`console:` ではなく `Host::Fds` の fd 1(`stdout:`)へ渡す。
- `test/lbc_helpers.rb` の `host` プログラム: 廃止した命令を使わない形にした(`BYTES_TO_ARRAY` の被覆は維持。全opcodeを使う一覧の検査は、廃止した4命令を対象から外した表で通る)。
- `test/unit/host_fd_builtins_test.rb`: 「札方式は変更しない」の検査を、「札方式が無く、fd の組込みが残る」に反転した(廃止が目的のため)。
- H001 の検査(`m8_module_test`・`mir_defer_lowering_m8_test`・`hir_string_m8_test`・`hir_block_m8_test`・`ir_*_cli_m8_test`)は、「Host の組込みはMIR経路の範囲外」の例として `host_write_line`・`host_read_text` を使っていたので、同じ性質の別の組込み(`host_close`・`host_open`)に置き換えた。期待する診断code・位置(その呼出しの行・列)は変えていない。`ir_module_cli_m8_test` だけ、メッセージが `Bytes` 型の未対応になる(判断7)。
- 追加: `test/unit/puts_fd_test.rb`(puts の fd 1 への書込み、部分write、進捗0、失敗、固定seedの差分、廃止の検査)、`test/integration/puts_fd_cli_test.rb`(`--disable-gems` の別プロセス)。

## 検証方針
参照評価器・VM・`--gc-stress` のVMの一致(値・標準出力・書込み回数・閉じ忘れなし)。固定seed(61)の乱数文章と乱数の分割で、期待する出力と一致。`examples/lines` が `--disable-gems`・`--gc-stress`・`build` + `exec` で `3`。閉じた標準出力・壊れたパイプでも異常終了しない。

## 未決のまま残る点(推測で確定しない)
- 標準出力への書込みの失敗を、`Err`・trap・終了コードのどれで知らせるか(判断3は「捨てる」だけの暫定)。
- 型パラメータ制約(#36)の後に、`Std::IO` を `Writer` の上に載せ直すか。
- `self_hosting.md` 10節の未決(フィールド書込み、型パラメータ制約、既定メソッド、保留中の値のタスク間共有)。

## 影響
- 変更: `stdlib/io.lm`、`lib/luma/{builtins,vm,evaluator,luma}.rb`、`lib/luma/{vm/host_ops,vm/value_ops,evaluator/statements}.rb`、`lib/luma/bytecode/verifier/{structure,text_effects}.rb`、`lib/luma/cli/execution.rb`。
- 削除: `lib/luma/host/console.rb`、`lib/luma/host/text_files.rb`。
- ADR 0025 の判断5・6・9は、このADRで上書きされた(ADR 0025 に注記)。
