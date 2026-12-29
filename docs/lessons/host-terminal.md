# 端末制御の Host ABI(host_term_raw・host_term_size・host_poll)

Issue #102、ADR 0107・0113・0115(暫定)。vi 風エディタ(#98)が使う Host の呼出し3つ。`Std::Terminal`(#96)はまだ無い。

## 解く問題
対話端末は、行バッファ・エコー・シグナル文字(Ctrl+C など)を端末ドライバが処理する(cooked)。エディタは1キーずつ受け取りたいので、raw モードにする。落ちたときに raw のまま残ると、利用者のシェルが壊れる。だから「必ず戻す」が主題になる。

## 呼出し
| 呼出し | 意味 | 結果 |
|---|---|---|
| `host_term_raw(fd, 1)` | raw にする(冪等) | 0。TTY でなければ `-3`(`InvalidInput`)、`host_take_error_message()` は `not a terminal` |
| `host_term_raw(fd, 0)` | 開始前の状態へ戻す(冪等。TTY でなくても 0) | 0 |
| `host_term_size(fd)` | 行 × 65536 + 列 | 不明は 0(擬似端末など)。TTY でなければ `-3` |
| `host_poll(fd, ms)` | 入力を待つ | 1=読める(EOF を含む)、0=時間切れ |

キー入力は既存の `host_read(0, max)`、画面は `host_write(1, bytes)` に ANSI 列を書く。

## 小さい例(観察)
```
def main: Int
  r = host_term_raw(0, 1)
  defer do
    c = host_term_raw(0, 0)
    ()
  end
  host_term_size(1)
end
```
標準入力がパイプのとき、`host_term_raw(0, 1)` は `-3` を返し(例の `main` は標準出力の大きさ `host_term_size(1)` を返す。標準出力も端末でなければ `-3`)、`defer` の `host_term_raw(0, 0)` は成功する。実行: `echo | ruby --disable-gems -Ilib bin/luma run FILE.lm`。`ruby -Ilib bin/luma disasm` で `TERM_RAW`・`TERM_SIZE` の命令が見える。

## 対応するコード
- `lib/luma/host/terminal.rb`: `Host::Terminal`(1本の端末。raw の保存と書戻し、サイズ、入力待ち)。`io/console` はここだけ。偽IO(`raw!`・`cooked!`・`winsize`・`tty?`・`wait_readable`)を注入してテストする。
- `lib/luma/host/fd_terminal.rb`: fd と `Terminal` の対応、戻り値(Int)への変換、安全網 `restore_terminals`。
- `lib/luma/cli/execution.rb`: 実行の終わりに `ensure` で安全網を呼ぶ。`host_exit` は `defer` を走らせない(ADR 0073)ので、raw のまま `host_exit` すると、Host が戻して `warning: terminal restored by host (raw mode was not closed)` を出す。
- 命令 `TERM_RAW`・`TERM_SIZE`・`POLL`(`.lbc` の `format_version` は 1 のまま)と、C1 の Verifier・組込みの表(ADR 0114)。

## 意図的な失敗
raw にして戻さずに終わるプログラムを、TTY の標準入力で `run` すると、終了コードは通常どおりで、stderr に警告が出る(偽の端末を使う `test/unit/host_term_builtins_test.rb` で検査。実端末では未検証)。パイプの標準入力では、raw にできない(`-3`)ので警告は出ない。上の小さい例が `-3` を表示するのは、その理由。

## 制約と次
実端末・`SIGWINCH`・`SIGTSTP`・`SIGHUP`・他の OS は未検証。`SIGKILL` 後は端末が raw のまま残る(`stty sane`・`reset` で直す)。全角幅・キャンセルは範囲外。次は `Std::Terminal`(#96)と偽端末の結合試験基盤(#97)。
