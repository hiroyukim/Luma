# M7: 基本stdlib(Std::IO / Std::FS)と行数プログラム

## 解決する問題と理論用語
言語を実用にするには、入出力とファイルの読込みが要る。ここでは**標準ライブラリを、その言語自身とHost API(言語の外の世界への窓口)で書く**。Rubyの `puts` や `File.read` をそのまま公開せず、小さな固定の低水準命令(**組込み**、intrinsic)だけをHostにつなぎ、`puts`・`read_text` は対象言語の関数として書く。失敗は例外ではなく**値**(`Result`)で返し、プログラムのバグ(trap)と区別する。最初の実用到達点は、UTF-8ファイルの**行数**を数えるプログラム(設計書9節)。根拠は設計書3.6・8・9・12節、決めた細部は ADR 0025(暫定判断)。

## 小さい入力例と変換前後
`examples/lines/main.lm`(+ `linecount.lm`、`sample.txt`)。
```ruby
require "std/fs"
require "std/io"
require "linecount"

def main: Result[Unit, Error]
  text = try(Std::FS.read_text("examples/lines/sample.txt"))
  puts("#{LineCount::count(text)}")
  Ok(())
end
```
```sh
ruby -Ilib bin/luma run examples/lines/main.lm        # 3 (sample.txt は "alpha\r\nbeta\r\ngamma")
```
`require` はLoaderが静的に読み込み(ADR 0024)、`stdlib/fs.lm` の `Std::FS.read_text`、`stdlib/io.lm` の `Std::IO.puts`、プロジェクトの `LineCount::count` が1つのプログラムになる。短縮形 `puts(x)` は `Std::IO.puts(x)` へ解決される。

行数の規則(`LineCount::count`): 空は0行。LF(0x0A)の数を数え、空でなく最後がLFでなければ+1。CRLFはLFが1つなので1改行。
| 入力 | 行数 |
|---|---|
| `""` | 0 |
| `"a"` | 1 |
| `"a\n"` | 1 |
| `"a\nb"` | 2 |
| `"a\r\nb\r\n"` | 2 |

## 理論がどのクラス・メソッド・データ構造に対応するか
| 理論 | 実装 |
|---|---|
| 標準ライブラリを言語で書く | `stdlib/io.lm`(`module Std::IO`)、`stdlib/fs.lm`(`module Std::FS`)、`stdlib/error.lm`(`struct Error`) |
| 名前空間 | `module Std::IO` は1つの名前(`Parser::Modules#parse_module_name`)。呼出し `Std::IO.puts(x)` は `parse_qualified_call`、解決は `Resolver` と `ResolverNames`(短縮形 `PRELUDE_ALIASES`) |
| Host API(外界への窓口) | `Host::Fds`(fd 0・1・2 と開いたファイル。標準出力は fd 1。ADR 0066)。VMと参照評価器に注入できるので、テストは偽I/Oを使う。(当初の `Host::Console`・`Host::TextFiles` は ADR 0071 で廃止) |
| 組込み(固定の低水準命令) | `Builtins::FUNCTIONS` の `host_open`・`host_read`・`host_write`・`host_close`(fd。`puts` は `host_write(1, ...)`)・`byte_array`、命令 `FD_*`・`BYTES_TO_ARRAY`(Verifier: `FdEffects`・`TextEffects`)。当初の `host_write_line`・`host_read_text` などは ADR 0071 で廃止 |
| 失敗は値 | `read_text` は `Result[String, Error]`。fd の `open`・`read_all` の結果から `Ok`/`Err` を作る(`stdlib/fs.lm`、ADR 0070。当初の札(ticket)方式は ADR 0071 で廃止) |
| `main` の結果 | `Entry.main_kind`、`CLI::Execution#report_value`: `Ok` は終了0、`Err` は `error: ...` と終了1 |

## 実行コマンドと期待結果・意図的な失敗例
```sh
ruby -Ilib bin/luma run examples/lines/main.lm           # stdout: 3 / 終了0
ruby -Ilib bin/luma ast examples/lines/main.lm           # require と Std::FS.read_text の呼出し
ruby -Ilib bin/luma build examples/lines/main.lm -o /tmp/lines.lbc && ruby -Ilib bin/luma disasm /tmp/lines.lbc | grep HOST_
```
意図的な失敗: `Std::FS.read_text("/nonexistent")` は `Err` になり、stderrに `error: cannot read /nonexistent: No such file or directory`、終了コード1。`Std::IO.nope(1)` は T047、`require "std/io"` を忘れた `puts("x")` は T002(未定義の関数)。

## 実装の制約と、次に発展させる点
- `puts` はStringだけ(Intは `"#{n}"` で変換)。制約付きジェネリクス・インターフェース(#22)の後に拡張する。
- `Std` を入れ子のモジュールにしていない(暫定)。Reader/Writer・部分read/write・`IoError`・`Std::Path`・書込みは未対応。
- 孤立CRは改行にしない。BOM・Unicodeの行区切りは扱わない。
- 行数は全文を配列にして数える(教材用の単純な実装)。ストリーム読みはReaderの導入後。
