# Std::Terminal: ANSI 出力列とキー入力の解析(Issue #96)

## 解決する問題と理論用語
端末は、画面の描画も入力も「バイト列」で行う。カーソルを動かす・行を消す・反転するには、**エスケープ列**(ESC=27 で始まる制御列。ECMA-48 の CSI = `ESC [`)を書く。矢印キーは、1バイトではなく `ESC [ A` のような**列**で届く。このとき解析器は、(1) 続きが来れば完成する**部分入力**と、(2) 続きが来ても不正な**不正入力**を区別する必要がある。さらに、ESC 単独のキーと矢印の先頭の ESC は、バイト列だけでは同じなので、**時間切れ**(次のバイトがしばらく来ない)で確定する。

`Std::Terminal`(`stdlib/terminal.lm`)は、これを Luma で書く。Host の呼出しは増やさない。出力は `Bytes` を返す純粋関数、入力は `Bytes` を読む解析である(ADR 0107・0123)。

## 小さい入力例
```
require "std/terminal"
Std::Terminal.cursor_to(3, 5)      # 27,91,51,59,53,72  = ESC [ 3 ; 5 H
Std::Terminal.parse_key(bytes, 0, false)
```

## 対応表
出力(1始まりの行・列。n は個数):

| 関数 | 列 | バイト |
|---|---|---|
| `cursor_to(r, c)` | `ESC [ r ; c H` | 27,91,…,72 |
| `cursor_up/down/forward/back(n)` | `ESC [ n A/B/C/D`(n<=0 は空) | …65/66/67/68 |
| `clear_line` / `clear_to_line_end` / `clear_screen` | `ESC [ 2K` / `ESC [ K` / `ESC [ 2J` | |
| `reverse_on` / `reset_style` | `ESC [ 7m` / `ESC [ 0m` | |
| `cursor_hide` / `cursor_show` | `ESC [ ?25l` / `ESC [ ?25h` | |

入力(`parse_key(b, pos, eof)` が `KeyParsed(キー, 幅)`・`KeyIncomplete`・`KeyInvalid(読み飛ばす幅)` を返す):

| バイト | 結果 |
|---|---|
| 0x20〜0x7E、多バイト UTF-8 | `KeyChar(スカラー値)` |
| 13・10 / 127・8 | `KeyEnter` / `KeyBackspace` |
| 1〜26(上を除く) | `KeyCtrl(c+96)`(小文字の符号) |
| `ESC [ A〜D`、`ESC O A〜D` | `KeyUp`・`KeyDown`・`KeyRight`・`KeyLeft` |
| 他の CSI・SS3、`ESC x` | `KeyUnknown`(列の全幅を消費) |
| `ESC` 単独(`eof` が偽) | `KeyIncomplete`、(`eof` が真)`KeyEsc` |
| `E3 81`(UTF-8 の途中) | `KeyIncomplete`(`eof` が真なら `KeyInvalid(2)`) |
| `80`、`C0`、`E3 41` | `KeyInvalid(1)`(続きが来ても有効にならない) |

## 実装との対応
- `Key`・`KeyParse`(列挙型)、`parse_key`(解析。UTF-8 の規則は `Std::Text.decode_scalar` と同じ)。
- `read_key[R: Reader](r, pending)`: 実端末ではなく `Reader` 越し。`pending` に未消費バイトを持ち、部分 read(1バイトずつでも)から1キーを組み立てる。
- `take_timeout(pending)`: `host_poll(0, 50)` が時間切れのとき、`pending` の ESC 単独などを確定する。
- `write_all[W: Writer](w, bytes)`: 部分書込みを反復する。偽 I/O は `Std::Mem`(`MemReader`・`MemWriter`)。

## 実行と期待結果
`test/unit/std_terminal_test.rb`(`bundle exec ruby -Ilib:test test/run.rb`)が、参照評価器と VM の両方で、上の表を検査する。

## 意図的な失敗例
- `parse_key(bytes([27, 91, 49, 13]), 0, false)` は `KeyInvalid(3)`: CSI の途中の制御バイト(13)は、続きが来ても最終バイトにならない。`read_key` は `Err(InvalidData)` を返し、`ESC [ 1` を読み飛ばす。
- `parse_key(bytes([0xE3, 0x81]), 0, false)` は `KeyIncomplete` だが、`eof` が真(入力の終わり)なら `KeyInvalid(2)`。「待てば直る」と「直らない」は別の結果である。
- `Std::Terminal.cursor_to(0, 0)` は、エラーではなく `ESC [ 1 ; 1 H`(1未満は1に丸める)。

## 制約と発展
- 全角・結合文字の列幅、マウス、ブラケットペースト、端末種別ごとの差(xterm 系のみ)は扱わない。Delete・F キー・Alt+文字は `KeyUnknown`。
- 画面に反映するには、`host_write(1, bytes)`(または `write_all`)で書く。raw モードの切替は `host_term_raw`(ADR 0107)。復帰は `defer`。
- 次: 偽端末の結合試験(#97)、vi 風エディタ(#98)。
