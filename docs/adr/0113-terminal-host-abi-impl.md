# ADR 0113: 端末制御の Host ABI の実装(host_term_raw・host_term_size・host_poll)(Issue #102、暫定)

日付: 2026-12-29 / 状態: **承認済み(2026-12-29、luma-cycleが自動承認。ユーザー委任。全テスト4553 runs 0 failures、RuboCop、性能比1.03/1.01を確認。luma-cycle・Issue #102 の実装担当が、ADR 0107 の「推奨のまま暫定で進めてよい」に従って置いた判断。後から覆せる)**。根拠: ADR 0107(承認済み。候補A、決定1〜6)、ADR 0065 決定1(戻り値は `Int`、負が失敗で `-r` が種別コード)、ADR 0066(fd 操作と偽I/O、命令の互換追加)、ADR 0073(`host_exit` は `defer` を走らせない)、`docs/spec/self_hosting.md` 5節・6節・8節、CLAUDE.md 1節・5節・7節。`docs/spec/` は編集しない(承認後に別の作業で `self_hosting.md` 6節へ反映する。この ADR が、仕様に未反映の差の記録)。

## 実装したもの
| 項目 | 内容 |
|---|---|
| 組込み | `host_term_raw(fd: Int, on: Int): Int`、`host_term_size(fd: Int): Int`、`host_poll(fd: Int, timeout_ms: Int): Int`(`lib/luma/builtins.rb`。名前は暫定) |
| 命令 | `TERM_RAW`(Int・Int → Int)・`TERM_SIZE`(Int → Int)・`POLL`(Int・Int → Int)。オペランドなし。ADR 0066 の `FD_*` と同じ互換追加。`.lbc` の `format_version` は 1 のまま。Verifier は型違い V012、スタック不足 V003、オペランドありは V002 |
| Host | `lib/luma/host/terminal.rb`(`Host::Terminal.new(io:)`: `raw!`・`cooked!`・`winsize`・`tty?`・`wait_readable`・`raw?`)。`Host::Fds` が fd ごとに `Terminal` を持ち、`call(:TERM_RAW \| :TERM_SIZE \| :POLL, args)` と `restore_terminals`(安全網)を足した |
| 安全網 | `CLI` の実行(`run`・`exec` の共通の `execute`)が `ensure` で `fds.restore_terminals` を呼ぶ。正常・`Err`・trap・`host_exit`・Host の例外のどの経路でも走る |
| 実行 | 参照評価器・VM・`--gc-stress` の VM が同じ `Host::Fds#call` を使う(命令の結果は `Int` だけで、ヒープに載る一時値は無い)。MIR 経路は対象外(`LUMA-H001`) |
| 範囲外 | `Std::Terminal`(#96)・偽端末の結合試験基盤(#97)・エディタ(#98)・キャンセル(M10 の後)・全角幅 |

## 暫定判断(ADR 0107 の未決1〜5。推奨のまま)
1. **非 TTY の診断は値だけ(未決1)**: `host_term_raw(fd, 1)`・`host_term_size(fd)` が TTY でない fd を受けたら、`InvalidInput`(3)の値(`-3`)とメッセージ `not a terminal`(`host_take_error_message()`)を返す。trap にしない。新しい診断 code は作らない(`LUMA-C002` も作らない)。`host_term_raw(fd, 0)` は TTY でなくても成功。
2. **安全網は警告だけ(未決2)**: raw のままだった端末を Host が戻したら、stderr に `warning: terminal restored by host (raw mode was not closed)` を出す。診断 code(W 区分)は付けない。戻せなかったときは `warning: could not restore terminal: <OSのメッセージ>`(例外にしない。終了処理の途中のため)。
3. **`host_term_size` は1つの `Int`(未決3)**: 行 × 65536 + 列。行・列は 1〜65535 に切り詰める。**行・列のどちらかが 0**(擬似端末など)なら全体を `0`(不明)にする(ADR 0107 は「ioctl が 0 を返したら 0」。片方だけ 0 のときの扱いは ADR に無く、行か列が 0 の端末に意味のある大きさは無いので 0 とした。**推測**)。
4. **`host_poll` は初版に入れる(未決4)**: `1`=読める(EOF を含む)、`0`=時間切れ。
5. **`/dev/tty`(候補D)は使わない(未決5)**: 標準入出力の fd だけ。

## 実装で決めた細部(ADR 0107 に細部が無いため、暫定。覆せる)
- `host_term_raw` の `on` は 0・1 だけ。それ以外は `InvalidInput`(`invalid raw flag: N`)。
- `host_term_raw`・`host_term_size` は、fd の**向きを問わない**(標準出力の端末にも使える)。`host_poll` は読める fd だけ(書き専用は `InvalidInput`、`fd N is not open for reading`)。開いていない fd は `Closed`(7。ADR 0066 判断3 と同じ。`host_term_raw(fd, 0)` も、開いていない fd なら `Closed`)。
- `host_poll` の `timeout_ms` が負なら `InvalidInput`(`timeout must not be negative, got N`)。**上限は 1 時間**(3,600,000 ms)に切り詰める(巨大な値で Ruby の待ちが壊れないように。`host_read` の 1 MiB 上限と同じ考え方。**推測**)。
- `wait_readable` を持たない IO(偽の標準入力 `StringIO`・通常のファイル)の `host_poll` は、常に `1`(POSIX の `poll` が通常ファイルを常に読めるとするのと同じ)。
- 保留中のメッセージは、3つの操作の開始で捨てる(ADR 0066 判断2 と同じ)。
- raw のままの fd を `host_close` したら、閉じる前に戻す(閉じた IO は戻せないため)。警告は安全網と同じ。標準入出力(0・1・2)の実体は閉じない(ADR 0066 判断5)ので、`host_close(0)` の後でも安全網は戻せる。
- `io/console` は、`Terminal` が**実の `IO`** を渡されたときだけ遅延して読む(`require "io/console"` は `lib/luma/host/terminal.rb` の中だけ)。偽IOだけの実行・端末を使わないプログラムは読まない。
- 元の状態への復帰の方法は、ADR 0115(`console_mode` の保存と書戻し。`cooked!` は元の状態とは限らない)。

## 未検証・制約
- **未検証**: 実端末(人間の入力)、`SIGWINCH`・`SIGTSTP`・`SIGHUP`、他の OS(macOS・Windows)(ADR 0107 の未決7・8)。擬似端末(PTY)は、テストに入れない(ADR 0107)。手元の実験(ADR 0115)は、再現できる手順をテストにしていない。
- `SIGKILL`・OOM・電源断では端末が raw のまま残る(ADR 0107「終了処理」5)。
- キャンセル(`Context`)との結び付けは M10 の後。`host_read(0, ...)` は入力までブロックする。
- `defer` による復帰は `Std::Terminal`(#96)の仕事。この Issue は Host 側の安全網までで、Luma 製のラッパは無い(`defer` を直接書いた Luma プログラムは、テストにある)。

## 影響
- 追加: `lib/luma/host/terminal.rb`、`docs/adr/0113〜0115`、テスト(`test/unit/host_term{inal,_fds,_builtins,_verifier}_test.rb`、`test/integration/host_term_disable_gems_test.rb`、`test/host_term_helpers.rb`)。変更: `host/fds.rb`・`builtins.rb`・`bytecode/verifier/{fd_effects,structure}.rb`・`cli/execution.rb`、`docs/dependencies.md`、C1 側(ADR 0114)。
- `docs/diagnostics.md`: 新しい診断 code は無い(既存の T001・T009・V001〜V003・V012・H001 を使う)。
- 参照評価器・VM の既存の挙動は変えない(既存の命令の意味は同じ)。
