# ADR 0025: 基本stdlib(Std::IO / Std::FS)と行数プログラム(Issue #25)

日付: 2026-12-25 / 状態: 承認済み(2026-12-25、luma-cycleが自動承認。ユーザー委任。内容は暫定判断として記録、後から覆せる)。根拠は設計書3.6節(読込み・出力の行、標準ライブラリ目標例)、3.3節/104行(`main` の戻り型)、8節(Goを参考にした標準ライブラリ)、9節(最初の実用到達点: 行数)、12節(M7)。設計書が定めない細部は、案が無い点を最小で保守的に置いた暫定判断で、実装で見直してよい。

**注記(ADR 0071、2026-12-25): 判断5(札方式の組込み・`host_write_line`)、判断6(`Host::Console`・`Host::TextFiles`・札)、判断9(CLI が `Console`・`TextFiles` を渡す)は、[ADR 0071](0071-retire-token-scheme.md) で廃止・上書きされた。`puts`・`read_text` は fd 経由(ADR 0069・0070・0071)。以下は当時の記録。**

## 範囲
Issue #25 の受け入れ条件: `Std::IO.puts` と短縮形 `puts`、`Std::FS.read_text`(Host経由)、行数(空0行・LF数+末尾非LFで1行・CRLFは1改行)、対象言語のテストと `main: Result[Unit, Error]` の `Err` は終了1。
含めない(Issueへ記録): Reader/Writer・部分read/write・Close・バッファ・copy、`Std::Path`、`puts` のIntなど非String引数、Std::Text、書込み系のFS API。Net/HTTP/JSON/Timeは範囲外。

## 暫定判断(目立たせる)
1. **`Std::IO` は入れ子にせず、1つのモジュール名として扱う。** `module Std::IO` の名前は `Std::IO`(文字列)。ADR 0023の「入れ子のモジュールは未決」はそのまま(`Std` というモジュールは存在しない)。構文の最小拡張: `module` の名前は `::` 区切りの大文字始まりの区間(`::` の前後に空白は置けない、違反はP005)。
2. **呼出しの書式。** 設計書どおり `Std::IO.puts(x)`(最後の区切りが `.`)を受ける。既存の `Std::IO::puts(x)`・`App::f(x)` も同じ意味で使える。ASTの `Call.name` は書かれたとおり(`Std::IO.puts`)で、Resolverが平らにした関数名は `Std::IO::puts`(`disasm` などに出る)。`.` の直後・前も空白不可、括弧必須(P005)。
3. **短縮形 `puts(x)`**: Resolverの表(`PRELUDE_ALIASES`)で `Std::IO.puts` へ解決する。条件: `Std::IO` に `puts` があり(= `require "std/io"` 済み)、ローカル・仮引数に隠されておらず、**利用者のトップレベルに同名の関数が無い**(利用者の定義が優先。奪わない)。`print` など他の短縮形は作らない。
4. **`require "std/io"` / `"std/fs"` は `stdlib/io.lm` / `stdlib/fs.lm`(ADR 0024の標準ライブラリroot)を読む。** ファイルとmoduleの対応は強制しない(ADR 0024)が、規約として `std/io.lm` は `module Std::IO`、`std/fs.lm` は `module Std::FS`。共通の `struct Error`(フィールド `message: String`)は `stdlib/error.lm`(`require "std/error"`)に置き、`std/io`・`std/fs` が読む。したがって `Error` はpreludeではなく、`std/*` をrequireしたときだけ使える(`main: Result[Unit, Error]` には `require "std/fs"` などが要る)。利用者が `Error` を定義すれば型名の衝突(T005)。
5. **標準ライブラリは自作言語とHost APIで実装する(CLAUDE.md第8節)。** `puts` と `read_text` は `.lm` の関数で、低水準の組込み関数(名前は暫定、`stdlib/` の中での使用を想定)を呼ぶ: `host_write_line(String): Unit`、`host_read_text(String): Int`、`host_take_text(Int): String`、`host_error_message(Int): String`、`byte_array(Bytes): Array[Int]`。Rubyの任意メソッドや内部オブジェクトは公開しない(固定の命令表だけ)。
6. **Hostの窓口(`lib/luma/host/`)**: `Host::Console`(`puts`: 常に1つの改行を足して書く。IO注入)と `Host::TextFiles`(注入された `Host::FileSystem#read` だけでファイルを読む)。**組込み関数はInt/Stringなどの単純な値だけを返せる**ので、`Result` を作る部分は対象言語側に置いた。読込みは「札(ticket)」を返す: 正=成功(本文を保持、`host_take_text` で1回だけ取り出す)、負=失敗(メッセージを保持、`host_error_message` で1回だけ取り出す)。`stdlib/fs.lm` の `read_text` が札の符号で `Ok(String)` か `Err(Error)` を作る。失敗(読めない、UTF-8でない)はtrapでなく値(CLAUDE.md第6節: Err と trap を分ける)。メッセージ: `cannot read <path>: <OSのメッセージ>` / `cannot read <path>: not valid UTF-8`。札の表は本文を保持するRuby文字列で、自作ヒープのGCルートの対象ではない(取り出した時点でヒープへ割り当てる)。Rubyの `File.read` を使う読込みの本体は既存の `Host::FileSystem` のまま。
7. **`byte_array` と行数。** 対象言語に文字列・Bytesの添字が無いため、Bytesを `Array[Int]`(各バイト0〜255)にする最小の組込みを足した。行数は `examples/lines/linecount.lm`(`LineCount::count`)で対象言語に書く: LF(10)の数、さらに非空で最後のバイトがLFでなければ+1。CRLFのLFが1つの改行になる(CRは数えない)。**孤立したCR(`a\rb`)は改行にしない**(設計書は孤立CRを定めないため、暫定)。UTF-8のマルチバイトの途中のバイトは0x80以上でLF(0x0A)と衝突しない。
8. **`main` の戻り型(設計書104行)。** `def main: Int`・`def main: Unit`・`def main: Result[Unit, Error]` を許可(それ以外は T012)。`Int` は従来どおり値を表示。`Unit`/`Ok` は値を表示せず終了0。`Err(e)` は `error: <e.message>` をstderrに出して終了1(診断codeは付かない: 失敗は診断ではなくプログラムの結果)。戻り型は `.lbc` の関数表にあるので、`exec` も同じ。Resultの型の検査は名前だけ(`Result` + 型引数 `Unit`, `Error`)。
9. **CLIのHost。** `CLI` は `Host::Console.new(@stdout)` と `Host::TextFiles.new(@fs)` をVMに渡す。`puts` の出力は、`main` の値の表示と同じstdout。`read_text` の相対パスはカレントディレクトリからの相対(rootの制限はしない)。

## 診断code
新しいcodeは作らない(割当てを予約した T053〜T059・R006〜R009・V018〜V025 は未使用)。`LUMA-T012` の意味を拡張(`main` の戻り型)。Verifierは新しい命令の型の不一致を既存の V012、アリティを V003 で拒否する。

## 新しい命令
`HOST_WRITE`(String→Unit)・`HOST_READ`(String→Int)・`HOST_TAKE`(Int→String)・`HOST_ERROR`(Int→String)・`BYTES_TO_ARRAY`(Bytes→Array[Int])。いずれも引数1個・結果1個(`.lbc` の `format_version` は 1 のまま。ADR 0015の互換追加)。

## 変更した既存テスト(仕様上の理由)
- `run_m4_cli_test`: `def main: Unit` を拒否する検査を、許可に合わせて `Result[Unit, String]` の拒否へ(設計書104行、M7で `Unit`/`Result` を許可)。
- `require_cli_test`: 「`std/io` が無い」検査を、存在しない `std/nothing` へ(`std/io` が実在するようになったため。T049の位置・メッセージは同じ)。
- `lbc_helpers` に新しい命令を使うプログラム `host` を追加(全opcodeの被覆の検査のため)。

## 未決のまま残る点(推測で確定しない)
- 入れ子のモジュール(`Std::IO` を `Std` の中の `IO` とする)、`puts` のString以外(Int・Bool)の受入れ(制約付きジェネリクス・インターフェースが要る、#22)、Reader/Writer/IoError。
- 孤立CR・Unicodeの行区切り(U+2028 など)・BOMの扱い。
- 実OSのファイルでの `read_text` の上限サイズ・パス制限。
- 札の寿命(取り出されなかった札は残る)。

## 影響
- 追加: `stdlib/{error,io,fs}.lm`、`Host::Console`・`Host::TextFiles`、`ResolverNames`、`examples/lines/`。
- 教材: `docs/lessons/m7-stdlib.md`。
