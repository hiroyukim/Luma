# 教材: File 型と書出しバッファ(SH1の最初の単位、Issue #61、ADR 0069)

## 解決する問題と用語
OS に触れる部分(ファイルの fd)は Host が最小の操作だけを持ち、読み書きの「論理」(部分read・部分write・進捗0・EOF・失敗の値・バッファ)は言語自身(Luma)で書く、というセルフホストの方針(ADR 0065)を、`File` 型で具体化する。用語: 部分read/write(要求より少なく読み書きしてよい)、EOF(0バイトのread)、進捗0(正の長さの書込みが0を返す)、バッファ(小さい書込みをまとめて Host の呼出しを減らす)。

## 小さい例
```
require "std/file"
w = Std::File.buffered(f, 16)   # f は Std::File.open(path, 1) で開いた File
w.write(to_bytes("hello, "))     # 溜めるだけ(Host は呼ばれない)
w.write(to_bytes("buffered "))   # 16 バイトちょうど: まだ溜める
w.write(to_bytes("world\n"))     # 16 を超えるので、先に溜めた分を host_write で流す
w.close()                         # 残りを流して File を閉じる
```
`luma run examples/file/main.lm -- /tmp/demo.txt` は `pending before close: 6` と `read back 22 bytes` を出す(期待どおり)。存在しない場所を渡すと、`error: cannot open ...: ...`(stderr)で終了コード1。

## どのコードに対応するか
| 理論 | 場所 |
|---|---|
| 種別コード(負の戻り値 `-r`)から `IoKind` | `Std::File.kind_of_code`、`io_error`(`stdlib/file.lm`) |
| Reader・Writer・Closer の契約 | `impl Reader for File` など。契約は ADR 0056・0064 |
| 部分write・進捗0の反復 | `Std::File.drive`(`write_all` と `flush` が共有) |
| 部分readの反復 | `Std::File.read_all` |
| バッファ | `struct BufWriter`(`buf: Array[Int]`、`capacity`) |
| 失敗は値 | `Result[..., IoError]`。trap にしない |
| 閉じ忘れの検出 | 偽I/Oの `Host::Fds#open_handles` |

## 失敗例(テストが固定している)
- `read(0)` は `Err(InvalidInput)`。閉じた後の `read`・`write` は `Err(Closed)`(暫定判断。ADR 0069)。
- 進捗0の Host に `write_all` すると、無限に繰り返さず `Err(WriteZero)`。
- 書込みの途中で失敗する Host(ディスク満杯)では、届いた分(`"hel"`)はファイルに残り、`flush` の失敗では残りがバッファに残る。
- `close()` を忘れると、バッファのバイトはファイルに届かず、fd も台帳に残る。

## 制約と次の発展
`File` 専用で、`Reader`/`Writer` を型として受ける `copy` などは型パラメータ制約(#36)の後。

## 単位2: 行読みと read_text の置換(ADR 0070、暫定)
`Std::File.read_line(f)` は `Result[Option[String], IoError]`。
```
"a\r\nb\n\nc"  →  Some("a"), Some("b"), Some(""), Some("c"), None
```
CRLF は1つの改行(CR は行に含めない)、空の行は `Some("")`、EOF は `None`。`read(1)` を繰り返す(行の先を読み進めない。バッファ付きは `BufReader[R]` で #36 の後)。行が不正な UTF-8 なら `Err(InvalidData)`。
`Std::FS.read_text(path)` は、`open` → `read_all` → `close_quietly` → `string_from_utf8` の組合せで、札方式を使わない。不正な UTF-8 は `Err(Error(kind: Io(InvalidData)))`、メッセージは従来と同じ `cannot read PATH: 理由`。
実行例: `ruby --disable-gems -Ilib bin/luma run examples/lines/main.lm` は `3`。意図的な失敗: 存在しないパスは `error: cannot read ...: No such file or directory`(終了コード1)、`\xFF` を含むファイルは `error: cannot read ...: not valid UTF-8`。
対応: `Std::File.read_line`(`stdlib/file.lm`)、`Std::FS.read_text`(`stdlib/fs.lm`)。
## 単位3: puts の fd 1 化と札方式の廃止(ADR 0071、暫定)
解決する問題: 標準出力もファイルと同じ fd 操作(`host_write(1, bytes)`)で書けるので、出力専用の窓口(`host_write_line`・`Host::Console`)と、読込み専用の「札」(`host_read_text`・`host_take_text`・`host_error_message`・`Host::TextFiles`)は要らなくなった。Host は fd の入口だけ、論理(改行を足す、部分書込みの反復)は言語側に置く。
```
puts("héllo")   # = host_write(1, to_bytes("héllo\n")) を、書き切るまで反復
```
変換前後: 以前は文字列を丸ごと Ruby の `Console#puts` に渡し、1回で「本文 + LF」が書かれた。今は `Std::IO.puts`(`stdlib/io.lm`)が `Bytes` にして `host_write` を呼び、返った書込みバイト数だけ進めて残りを再び書く(`write` は一部だけ書いてよい)。進捗0(`0`)・失敗(負)は、そこで打ち切る(`puts` は `Unit` を返すので失敗を返せない。暫定。従来は閉じた標準出力でRubyの例外が漏れた)。
対応: `Std::IO.puts`(`stdlib/io.lm`)、`Host::Fds#write`(fd 1 は注入された標準出力。`lib/luma/host/fds.rb`)。`puts` が `File` 型を使わないのは、`std/file` が `std/io` の契約(`Reader`・`Writer`・`Closer`)を使うので循環するため。
実行例と期待結果: `ruby --disable-gems -Ilib bin/luma run examples/lines/main.lm` は `3`(`--gc-stress` でも同じ)。意図的な失敗: `host_write_line("x")` は、組込みが無いので、その呼出しの位置で型検査が拒否する。`luma exec` は、廃止した命令(`HOST_WRITE` など)を含む `.lbc` を `LUMA-V001` で拒否する。
制約と次: 標準出力への書込みの失敗の知らせ方(`Err`・trap・終了コード)は未決。`Std::IO` を `Writer` の上に載せ直すのは #36 の後。`copy`・`BufReader[R]` も同じ。MIR化は未対応(`luma run --via mir` で `puts` を含むと `LUMA-H001`)。
