# Luma(仮称)

Rubyで実装する教育用プログラミング言語。設計は [docs/spec/compiler_blueprint.md](docs/spec/compiler_blueprint.md)、開発ルールは [CLAUDE.md](CLAUDE.md)。名称の重複・商標は未調査。

## 現在の状態: M0完了、M1・M2は一部実装

| 機能 | 状態 |
|---|---|
| SourceFile / Span / Diagnostic / Token | あり(M0の土台) |
| `luma tokens` | あり。算術式の字句解析 |
| Parser / AST / `luma ast` | あり(M1)。`--json` の形式は [ADR 0007](docs/adr/0007-ast-json-format.md)(暫定)。境界つき型パラメータ `def f[T: Iface]` は Parser・AST まで(Issue #73、[ADR 0085](docs/adr/0085-bounded-type-params-parser-ast.md)、暫定)。複数境界は `LUMA-P008`。型検査と単相化時の境界検査は Issue #74(下の行) |
| ジェネリックな構造体 `struct Pair[A, B]`(Issue #92、[ADR 0130](docs/adr/0130-generic-structs.md)、暫定。[教材](docs/lessons/m12-generic-structs.md)) | あり。宣言 `struct Pair[A, B]`、生成は型引数を明示した `Pair[Int, String].new(first: 1, second: "a")`(推論なし)。列挙型と同じ単相化で、`Pair[Int,String]` を具体的な構造体として生成(上限は列挙型と共通の128、`LUMA-T022`)。型引数の個数違いは `LUMA-T024`。`.lbc`・Verifier・`format_version` は不変。参照評価器・VM・`--via mir\|ssa\|opt`・`--gc-stress` で一致。制約: 境界つき・変性・推論・`impl` は未対応。**C1(Luma製)は未移植**で、`ast`・`build` は「未対応」と表示して終了コード2 |
| 境界つき型パラメータの型検査(`def f[T: Iface]`、Issue #74、[ADR 0087](docs/adr/0087-bounded-type-params-typecheck.md)、暫定。[教材](docs/lessons/m8-bounded-type-params.md)) | あり。本体で境界のメソッドだけを呼べ(それ以外は `LUMA-T001`)、型引数が `impl` を持たなければ `LUMA-T071`、境界が未定義・インターフェースでなければ `LUMA-T060`。単相化後は `Type@Iface.method` への通常の呼出しで、VM・Verifier・`.lbc` は不変。参照評価器・VM・`--via mir\|ssa\|opt`・`--gc-stress` で一致。制約: 境界は型パラメータごとに1つ、型引数は明示、ジェネリックな構造体・孤児規則の見直しは対象外。C1(Luma製Parser)は境界の構文を受理し C0 とバイト一致(Issue #83、ADR 0089)。C1 の型検査・単相化の境界は未移植(SH3) |
| 参照評価器 / コンパイラ / VM / `luma run` | あり(M2・M4)。`def main: Int` の戻り値を表示。ローカル・if/while・関数・再帰。ゼロ除算はtrap(終了コード1)、再帰上限1000超過は `LUMA-R002` |
| Verifier / trace / 型検査 | あり(M3・M4) |
| `Array[T]` の `len` / `pop` | あり(Issue #51、[ADR 0059](docs/adr/0059-array-len-pop.md)、暫定)。`xs.len(): Int`、`xs.pop(): Option[T]`(空は `None`)。新しい命令 `ARRAY_POP`。MIR対応は未実装(`luma ir` は LUMA-H001)。[教材](docs/lessons/m5-arrays.md) |
| `Map[K, V]`(組込みのジェネリック型) | あり(Issue #52、[ADR 0061](docs/adr/0061-map-builtin-type.md)、暫定。[教材](docs/lessons/m5-maps.md))。空の Map は `Map[K, V]()`。`set`・`get: Option[V]`・`has`・`remove: Bool`・`len`・`keys: Array[K]`(挿入順、削除して再挿入は末尾)。キーは `Int`・`String`(内容で比較)・`Bool` だけ(それ以外は LUMA-T069)。新しい命令 `NEW_MAP`・`MAP_*`、ヒープ種別 `:map`。MIR対応は未実装(`luma ir` は LUMA-H001)。`Set`・リテラル・`values()` は未対応 |
| `Bytes` と `String` の組込み5つ | あり(Issue #53、[ADR 0062](docs/adr/0062-bytes-string-builtins.md)、暫定。[教材](docs/lessons/m5-strings.md))。`bytes_get(b, i): Int`・`bytes_slice(b, start, len): Bytes`(コピー)・`bytes_concat`・`bytes_from_array(Array[Int])`・`string_from_utf8(b): Option[String]`(不正なUTF-8は `None`)。範囲外は LUMA-R006、バイトの範囲違反は LUMA-R007。新しい命令 `BYTES_GET`・`BYTES_SLICE`・`BYTES_CONCAT`・`BYTES_FROM_ARRAY`・`STR_FROM_BYTES`。`Bytes` への `==` は従来どおり T001。MIR対応は未実装(`luma ir` は LUMA-H001)。`Std::Bytes`・`Std::Text` は次の行 |
| `Std::Bytes`・`Std::Text`(Luma製) | あり(Issue #54、[ADR 0063](docs/adr/0063-std-bytes-text-impl.md)、暫定。[教材](docs/lessons/m7-std-bytes-text.md)、`examples/text.lm`)。`require "std/bytes"`: `get`・`slice`・`concat`・`from_array`・`length` と、ループで書いた `equals`・`starts_with`・`index_of`。`require "std/text"`: `decode_scalar(bytes, pos)`(値と幅。不正は `None`)・`line_column(bytes, offset)`(1始まりの行と、スカラー値単位の列。C0の位置計算と差分テスト)・`parse_int(String)`。MIR対応は未実装 |
| `IoKind`・`IoError`・`Error{kind,message}`・`Std::IO.to_error` | あり(M7、[ADR 0060](docs/adr/0060-error-kind-variants.md)、暫定。[教材](docs/lessons/m7-io-error.md))。Hostの失敗コードから `IoKind` への対応は未対応 |
| `Reader`・`Writer`・`Closer` と `Std::Mem`(メモリ上の具体型) | あり(Issue #56、[ADR 0064](docs/adr/0064-reader-writer-closer-impl.md)、暫定。[教材](docs/lessons/m7-reader-writer-closer.md)、`examples/io_contract.lm`)。`require "std/io"` でインターフェース3つ、`require "std/memio"` で `MemReader`・`MemWriter` と `Std::Mem.write_all`・`read_all`・`close_quietly`。契約テストは具体型ごとに同じケース表を適用する(インターフェースを型として使えないため)。任意の `Reader`/`Writer` を受ける `copy` などは型パラメータ制約(#36)の後、`File` とHostのfd操作は未対応 |
| `host_exit(code)`(SH2) | あり(Issue #69、[ADR 0073](docs/adr/0073-host-exit-and-read-error-message.md)・[ADR 0074](docs/adr/0074-host-exit-impl.md)、暫定。[教材](docs/lessons/sh2-host-exit.md))。その場で終了し、code(0〜255)が終了コード。範囲外は `LUMA-R008`。`defer` は走らせない。新しい命令 `HOST_EXIT`(`format_version` は 1 のまま)。MIR化は未対応。タスク実行中の挙動は未決 |
| 端末制御の Host ABI `host_term_raw(fd, on)`・`host_term_size(fd)`・`host_poll(fd, timeout_ms)`(命令 `TERM_RAW`・`TERM_SIZE`・`POLL`。vi 風エディタ用) | あり(Issue #102、[ADR 0113](docs/adr/0113-terminal-host-abi-impl.md)・[ADR 0114](docs/adr/0114-term-instructions-in-c1.md)・[ADR 0115](docs/adr/0115-io-console-and-mode-restore.md)、暫定。ADR 0107 の候補A)。`lib/luma/host/terminal.rb`(`io/console`。偽IOを注入できる)。非 TTY は `InvalidInput`(`not a terminal`)の値、Host の終了処理が raw のままなら戻して警告。C1 の Verifier・組込みの表にも対応。**未検証**: 実端末・`SIGWINCH`・`SIGTSTP`・`SIGHUP`・他の OS。`Std::Terminal`(#96)は未実装 |
| Host の fd 操作・`host_args`・取り出し関数(SH0) | あり(Issue #58、[ADR 0066](docs/adr/0066-host-fd-abi-impl.md)、暫定。[教材](docs/lessons/sh0-host-fd.md))。`host_open`・`host_read`・`host_write`・`host_close`(戻りは `Int`、0以上が成功・負が失敗で `-r` が種別コード)、`host_args()`、`host_take_error_message()`・`host_take_bytes()`。fd 0・1・2 は標準入出力。ファイル・標準入出力・引数は `Host::Fds` で注入でき、偽I/Oで差し替える。新しい命令7つ(`FD_OPEN` など、`format_version` は 1 のまま)。`luma exec prog.lbc -- a b`(`luma run prog.lm -- a b` も)で `--` の後ろが `host_args()` の値(Issue #59、[ADR 0067](docs/adr/0067-exec-args-impl.md)、暫定。不正なUTF-8は `LUMA-C001`、終了コード2)。MIR化は未対応(札方式・`host_write_line` は SH1 の単位3で廃止、ADR 0071) |
| `File` 型・`read_all`・`write_all`・`close_quietly`・書出しバッファ `BufWriter`(SH1の最初の単位) | あり(Issue #61、[ADR 0069](docs/adr/0069-file-type-first-unit.md)、暫定。[教材](docs/lessons/sh1-file.md)、`examples/file/main.lm`)。`require "std/file"` で `File`(`Reader`・`Writer`・`Closer` を `impl`)、`Std::File.open`・`read_all`・`write_all`・`close_quietly`・`buffered`・`flush`。種別コードから `IoKind` への対応と `Result[..., IoError]` の組立てはLuma製。閉じた後の `read`・`write` は `Err(Closed)`(暫定)。`File` 専用(型パラメータ制約 #36 の前)。`Std::File.read_line`(LF区切り・CRLF対応・`Result[Option[String], IoError]`)と、`Std::FS.read_text` の fd 経由への置換([ADR 0070](docs/adr/0070-read-line-read-text.md)、暫定)。単位3([ADR 0071](docs/adr/0071-retire-token-scheme.md)、暫定): `Std::IO.puts` は fd 1 への `host_write`(部分書込みは反復、進捗0・失敗は打切りで `Unit`。従来はRuby例外が漏れた)。札方式(`host_read_text`・`host_take_text`・`host_error_message`)・`host_write_line`・命令 `HOST_WRITE` など4つ・`Host::Console`・`Host::TextFiles` は廃止(ADR 0025 の該当項を上書き)。`Evaluator.new`・`VM.new` は `console:`・`text_files:` を取らない(`fds:` だけ)。`copy`・`BufReader[R]` は #36 の後。MIR化は未対応 |
| 決定的な `.lbc` 出力・`bootstrap/`・`docs/selfhost/status.md`(SH0) | あり(Issue #60、[ADR 0068](docs/adr/0068-sh0-base-impl.md)、暫定。[教材](docs/lessons/sh0-bootstrap.md))。同じ入力の `luma build` は、配置・cwd・パスの指定が違っても同じバイト列(埋め込むソースのパスはプロジェクトroot相対)。`luma exec` は Lexer・Parser・Resolver・型検査・Compiler を読み込まない(`autoload`、別プロセスで `$LOADED_FEATURES` を検査)。`bootstrap/README.md` に C0→C3 の手順(C1〜C3は未実装、`compiler/main.lm` は未作成)。C0の機能ごとの移植状況は全て未移植。Luma製コンパイラ・固定点の検査は未実装 |
| C1の入口 `compiler/main.lm` と Source・Span・Diagnostic のLuma実装(SH2の最初の単位) | あり(Issue #62、[ADR 0072](docs/adr/0072-sh2-entry-source-span-diagnostic.md)、暫定。[教材](docs/lessons/sh2-entry-source-diagnostic.md))。`luma exec c1.lbc -- tokens か ast FILE` は引数処理とソース読込み。`tokens` は Issue #65、`ast` は Issue #66 で実装(Parser 前半の範囲外の構文は「未対応」と表示して非0)。位置計算・診断の整形はC0との差分テストで一致。終了コードは `host_exit` で返し、C0と一致(CLI不正・読込み失敗・未対応は2、Issue #71。`error: exit status` の行は無い)。読込み失敗の文言もC0と一致(`luma: cannot read PATH: 理由`、Issue #70、ADR 0073) |
| コンパイラ内部用の最小JSON整形器 `compiler/json.lm`(SH2) | あり(Issue #63、[ADR 0075](docs/adr/0075-minimal-json-writer.md)、暫定)。`Luma::Json.pretty` がC0の `JSON.pretty_generate` とバイト一致(エスケープ・非ASCII・入れ子・固定seed、差分テストあり)。空の配列・オブジェクトは `[]`・`{}` に固定(Issue #72、[ADR 0078](docs/adr/0078-sh2-json-format-and-unicode-limit.md))。C0 の `--json` は自前整形 `Luma::JsonWriter` で json gem の版に依存しない。`Luma::Json.pretty(v)` が既定、旧形式は `pretty_with` の比較用のみ。パーサ・Std::JSON は範囲外。`ast --json` は Issue #66 で使用 |
| LexerのLuma実装 `compiler/{token,lexer,inspect,token_print}.lm`(SH2) | あり(Issue #65、[ADR 0077](docs/adr/0077-sh2-lexer-luma.md)、暫定。[教材](docs/lessons/sh2-lexer.md))。`luma exec c1.lbc -- tokens FILE [--json]` が、`examples/` 全件・字句エラー入力(L001〜L004、終了コード2)・境界入力でC0とバイト一致(差分テスト、変異12件を全件検出)。状態はフィールド書込み(#33)を使わない。制約: 未割当ての Unicode 文字を含む文字列の `tokens` テキスト出力はC0と違う(Ruby の `inspect` の表を持たない)。`ast` は Issue #66(次の行) |
| AST と Parser のLuma実装 `compiler/{ast,parser,ast_print}.lm`(SH2) | あり(Issue #66。前半は[ADR 0083](docs/adr/0083-sh2-parser-front-half-luma.md)、後半は[ADR 0084](docs/adr/0084-sh2-parser-back-half-luma.md)、暫定。[教材](docs/lessons/sh2-parser.md))。`luma exec c1.lbc -- ast FILE [--json]` が、C0の文法の全体(式・文・`def`・`if`/`while`・型注釈・配列・呼出し・型適用・メソッド・`try`・文字列補間と、`struct`/`enum`/`module`/`require`/`interface`/`impl`/`case`/`defer`/`do` ブロック/`A::b`/`Name.new(...)`)でC0とバイト一致(`examples/` 全件・構文エラー入力 P001〜P007・生成入力・UTF-8・CRLF・境界入力、差分テストあり、Parser への変異44件を全件検出)。状態はフィールド書込み(#33)を使わず、エラーは `Result` と `try`。制約: 括弧・`if`・`case`・`do` の入れ子は約50〜85段まで(VM の呼出し深さ。C0はもっと深い)。型パラメータ境界 `[T: Iface]`(#73)も C1 の Parser が読み、`ast`・`ast --json`・診断(P008・P009)が C0 とバイト一致(Issue #83、[ADR 0089](docs/adr/0089-sh2-parser-bounded-type-params-luma.md)、暫定。変異44件を全件検出)。SH2 完了判定は [ADR 0086](docs/adr/0086-sh2-completion.md)・[教材](docs/lessons/sh2-completion.md)(`compiler/*.lm` を含む完全版 `rake diff:full` は1296件が全件一致) |
| C1 の `build`(SH3 の最初の縦スライス。Int/Bool/Unit) `compiler/{ty,bytecode,symbols,ast_access,subset,resolver,typecheck,codegen,lbc,build}.lm` | あり(Issue #75、[ADR 0088](docs/adr/0088-sh3-core-build-slice.md)・[ADR 0091](docs/adr/0091-lbc-json-without-gem-version-dependence.md)・[ADR 0092](docs/adr/0092-c1-build-cli.md)、暫定。[教材](docs/lessons/sh3-core.md))。`luma exec c1.lbc -- build FILE -o OUT.lbc` が、Int・Bool・Unit・算術・比較・論理(短絡)・ローカル変数・代入・if/while・`def`・再帰・`main`・式モードを、**C0 とバイト一致する `.lbc`** にする(`examples/` のうち範囲内の6件・`bench/` 2件・生成入力39件)。型エラー・修飾名・字句・構文エラーの診断(code・位置・文言)・終了コードも C0 と一致(診断入力42件)。範囲外(文字列・配列・構造体・列挙型・`case`・`try`・`defer`・`do`・ジェネリクス・`module`・`require` 等)は「未対応」と表示して終了コード2(22件)。C1 への変異39件を全件検出。`--disable-gems` で動き、C1 の `build` は Ruby 製の Lexer・Parser・Resolver・型検査・Compiler・Loader を読み込まない。**全機能ではない**: Loader・文字列以降の命令・HIR/MIR は未移植(Verifier は Issue #81 で Int/Bool/Unit の範囲だけ移植。次の行)で、C0→C1→C2→C3 の固定点はまだできない。C0 は、単相化の上限を 32→128、`.lbc` の空の配列を `[]`(json gem の版に依存しない)、書出し失敗の文言を OS のメッセージに変えた |
| C1 の `verify` と `build` での検証(SH3 の Verifier。命令66個・全部の表・型) `compiler/{vprog,vtypes,verify_ops,verify,lbc_read,jread,rbinspect}.lm` | あり(Issue #81、[ADR 0096](docs/adr/0096-sh3-verifier-entry-and-scope.md)・[ADR 0097](docs/adr/0097-c1-lbc-reader-and-json.md)・[ADR 0098](docs/adr/0098-sh3-verifier-tests-and-time.md)・[ADR 0108](docs/adr/0108-sh3-verifier-full.md)、暫定。[教材](docs/lessons/sh3-verifier.md))。`luma exec c1.lbc -- verify FILE.lbc`(C0 にも `luma verify FILE.lbc` を足した。読込みと検証だけで、実行しない)が、`.lbc` の読込み(`LUMA-B001`〜`B004`)と、命令66個すべての構造検査・流れ検査、5つの型の表と defer・ブロックの領域の検査(`LUMA-V001`〜`V018`)を行い、診断の code・位置・メッセージ・終了コードが C0 と一致(手書きの不正な `.lbc` 623件)。C0 が出す `.lbc` は全件受理。C1 の `build` は、すべての命令・表を、`.lbc` を書く前に検証する。変異を全件検出。「未対応」の経路は無い。**制約**: B001 の後ろの文言・JSON のコメントなどは C0 と違う(status.md) |
| C1 の `build`(SH3 の最初の縦スライス。Int/Bool/Unit) `compiler/{ty,bytecode,symbols,ast_access,subset,resolver,typecheck,codegen,lbc,build}.lm` | あり(Issue #75、[ADR 0088](docs/adr/0088-sh3-core-build-slice.md)・[ADR 0091](docs/adr/0091-lbc-json-without-gem-version-dependence.md)・[ADR 0092](docs/adr/0092-c1-build-cli.md)、暫定。[教材](docs/lessons/sh3-core.md))。`luma exec c1.lbc -- build FILE -o OUT.lbc` が、Int・Bool・Unit・算術・比較・論理(短絡)・ローカル変数・代入・if/while・`def`・再帰・`main`・式モードを、**C0 とバイト一致する `.lbc`** にする(`examples/` のうち範囲内の6件・`bench/` 2件・生成入力39件)。型エラー・修飾名・字句・構文エラーの診断(code・位置・文言)・終了コードも C0 と一致(診断入力42件)。範囲外(文字列・配列・構造体・列挙型・`case`・`try`・`defer`・`do`・ジェネリクス・`module`・`require` 等)は「未対応」と表示して終了コード2(22件。#76 で文字列・配列などが範囲内になり、今は17件)。C1 への変異39件を全件検出。`--disable-gems` で動き、C1 の `build` は Ruby 製の Lexer・Parser・Resolver・型検査・Compiler・Loader を読み込まない。**全機能ではない**: Verifier・Loader・文字列以降の命令・HIR/MIR は未移植で、C0→C1→C2→C3 の固定点はまだできない。C0 は、単相化の上限を 32→128、`.lbc` の空の配列を `[]`(json gem の版に依存しない)、書出し失敗の文言を OS のメッセージに変えた |
| C1 の `build`(SH3 の第2の縦スライス。文字列・Bytes・配列・Map) `compiler/{ty,typed,symbols,subset,resolver,typecheck,codegen,bytecode,lbc,build}.lm` | あり(Issue #76、[ADR 0093](docs/adr/0093-sh3-collections-slice.md)・[ADR 0094](docs/adr/0094-sh3-collections-bytecode-tables.md)・[ADR 0095](docs/adr/0095-sh3-collections-verification.md)、暫定。[教材](docs/lessons/sh3-collections.md))。#75 の範囲に、文字列(補間を含む)・Bytes・`Array[T]`(リテラル・空の宣言・添字・`push`/`set`/`len`/`pop`)・`Map[K, V]`(`Map[K, V]()` と6メソッド)・文字列と Bytes の組込み関数10個を足した。型付きの木を作り、`.lbc`(命令・文字列定数・配列型表・Map型表・列挙型表 `Option[T]`)が **C0 とバイト一致**(範囲内52件・`examples/` の4件 `strings`・`arrays`・`mir_array`・`mir_string`)。診断(`LUMA-T001`〜`T009`・`T012`・`T022`・`T024`・`T025`・`T044`・`T046`・`T069` ほか62件)・終了コードも C0 と一致。範囲外の添字・`bytes_get`・`bytes_slice` などの trap の `exec` 結果も一致。C1 への変異65件を全件検出。型注釈の `Option`/`Result`・構造体・列挙型・`case`・`try`・`defer`・`do`・`module`・`require`・Host の組込みは「未対応」(終了コード2)。`stdlib/` は全件が範囲外。**全機能ではない**: C0→C1→C2→C3 の固定点はまだできない |
| C1 の `build`(SH3 の第3の縦スライス。構造体・列挙型・case/in・Option/Result・try) `compiler/{decls,ty,typed,typecheck,codegen,bytecode,lbc,subset,resolver,vprog}.lm` | あり(Issue #77、[ADR 0100](docs/adr/0100-sh3-struct-enum-slice.md)、暫定。[教材](docs/lessons/sh3-struct-enum.md))。#76 の範囲に、構造体・列挙型・`Option`/`Result`・`case/in`・`try` を足し、`.lbc`・診断・警告・終了コードが **C0 とバイト一致**(範囲内39件・`examples/` の6件)。変異84件を全件検出。ジェネリックな利用者定義 enum・module・require・defer・do 等は「未対応」。C1 の Verifier は新命令を未対応とし、`build` は検証せず書く(C0 の `verify` が受理することを検査)。**全機能ではない**: 固定点はまだできない |
| C1 の `build`(SH3 の第4の縦スライス。ジェネリック関数の単相化・interface/impl。境界 `[T: Iface]` は未対応) `compiler/{mono,typecheck,codegen,typed,subset,resolver,ast_access}.lm` | あり(Issue #79、[ADR 0103](docs/adr/0103-sh3-generics-interface-slice.md)、暫定。境界つきの入力は「未対応」。教材 [docs/lessons/sh3-generics.md](docs/lessons/sh3-generics.md)) |
| C1 の `build`(SH3 の第4の縦スライス。defer・do ブロック・関数型・each) `compiler/{ty,typed,typecheck,codegen,bytecode,lbc,subset,resolver}.lm` | あり(Issue #80、[ADR 0101](docs/adr/0101-sh3-defer-block-slice.md)、暫定。[教材](docs/lessons/sh3-defer-block.md))。`luma exec c1.lbc -- build x.lm -o x.lbc`。C0 とバイト一致する差分テストと変異テスト付き。Host の組込みは未対応(「未対応」と表示)。ジェネリック関数・interface/impl・module は #79・#78 との統合後は範囲内。全機能の自己コンパイルではない |
| C1 の `build`(SH3 の Loader・Resolver。module・require・`A::b`) `compiler/{loader,resolver,build,cli,lbc,subset,strutil,ast_access}.lm` | あり(Issue #78、[ADR 0102](docs/adr/0102-sh3-loader-resolver.md)、暫定。[教材](docs/lessons/sh3-loader-resolver.md))。`luma exec c1.lbc -- build FILE -o OUT.lbc` が、`module`・静的 `require`(`std/error`・`std/bytes`・`std/text` を含む)・修飾名の呼出し・`puts` の短縮形を、**C0 とバイト一致する `.lbc`**(複数ファイルの関数表は Loader の展開順。作業ディレクトリに依らない)・診断・終了コードにする。変異を全件検出。`std/io`・`std/file` など Host の組込み(`host_write` 等)を使うファイルは「未対応」(#79 との統合後、`interface`・`impl`・`defer`・`do`・ジェネリック関数は範囲内。`std/io` が止まるのは Host の組込みの位置)。C0 は読んだファイルの診断の名前を `lib/u.lm`・`std/io.lm` にした(ADR 0102 決定4)。**全機能ではない**: 固定点はまだできない |
| C1 の `build`(SH3 の Host 組込み `host_*` と `std/io`・`std/file` の require) `compiler/{symbols,subset}.lm` | あり(Issue #86、[ADR 0104](docs/adr/0104-sh3-host-builtins-and-stdlib-require.md)、暫定)。`host_open` ほか8個を C0 と同じ署名・命令で移し、`std/io`・`std/file`・`std/fs`・`std/memio` を require する入力が C0 とバイト一致。`open_resource`・`close_resource` は未対応 |
| 自作ヒープ / マーク&スイープGC | あり(M5、[ADR 0014](docs/adr/0014-m5-heap-gc.md))。`luma run --gc-stress --gc-stats` |
| `.lbc`(JSON) / `luma build` / `exec` / `disasm` | あり(M7、[ADR 0015](docs/adr/0015-m7-lbc-format.md)、暫定)。`luma build x.lm -o x.lbc` → `luma exec x.lbc` |
| 型付きHIR / MIR(CFG) / `luma hir` / `luma ir` | あり(M8の最初の縦の1単位、[ADR 0027](docs/adr/0027-m8-hir-mir.md)、暫定)。Int/Bool/Unit・ローカル・if/while・関数が対象。`luma run --via mir`(MIR→バイトコード→VM)と `--via mir-interp`(MIRインタプリタ)で実行。範囲外は `LUMA-H001`。文字列(#31、ADR 0030)と配列(#32、[ADR 0033](docs/adr/0033-m8-array-mir.md)・0034、暫定。`xs[i]`・`push`/`set`・範囲外はtrap)と構造体(#33、[ADR 0035](docs/adr/0035-m8-struct-mir.md)・0036、暫定。`Name.new(...)`・`s.field`・入れ子・配列のフィールド)と列挙型(#34、[ADR 0039](docs/adr/0039-m8-enum-mir.md)・0040、暫定。`enum`・コンストラクタ・`case/in`・`Option`/`Result`の生成と照合。`defer` は #39 で対応)と、`try(expr)`(#38、[ADR 0041](docs/adr/0041-m8-try-mir.md)、暫定。`IsVariant` 分岐+Errの早期return+Okのpayload取出し)と、`module`・`require` による複数ファイルのプログラム(#43、[ADR 0047](docs/adr/0047-m8-module-mir.md)、暫定。関数は `App::f` の平坦な表。`Std::IO`・`Std::FS` はHost呼出しのため `LUMA-H001`。[教材](docs/lessons/m8-modules.md))も対象、`defer`(#39、[ADR 0048](docs/adr/0048-m8-defer-mir.md)・0049、暫定。登録は `DeferPush`、本体は登録時のローカルの写しを引数に取る別関数、終了(return・Err伝播・trap)で登録の逆順に実行する解放リスト方式。`open_resource`/`close_resource` だけHostを使う組込みとして対象。[教材](docs/lessons/m8-defer.md))も対象、ジェネリクス(#41、[ADR 0044](docs/adr/0044-m8-generics-mir.md)、暫定。単相化した関数 `f[Int]` と `enum Box[T]` の `Box[Int]`。型パラメータ制約・ジェネリックな構造体は対象外)と、`interface`/`impl` とメソッド呼出し(#42、[ADR 0050](docs/adr/0050-m8-interface-mir.md)・[0051](docs/adr/0051-m8-interface-mir-scope.md)、暫定。静的解決で `Rect@Shape.area` という通常の関数への `Call`。`Bytes` を使うReader/Writer契約は `LUMA-H001`。[教材](docs/lessons/m8-interfaces.md))と、`do ... end` ブロック・`each`(#40、[ADR 0052](docs/adr/0052-m8-block-mir.md)、暫定。閉包は「本体の関数 + 作ったフレーム」の値(`MakeBlock`/`CallBlock`、ヒープの値ではない)で、外側のローカルは値の写しでなく共有。SSAでは共有ローカルだけメモリに残る。ブロックの中のHost出力などは `LUMA-H001`。[教材](docs/lessons/m8-blocks.md))も対象 |
| SSA・基本最適化 / `luma ir --ssa` / `--opt` | あり(M8の2つ目の縦の1単位、[ADR 0028](docs/adr/0028-m8-ssa-opt.md)、暫定)。支配木・phi・SSA検証器・定数畳み込み・到達不能削除・コピー伝播・不要計算削除(div/remとCallは消さない)・最適化ログ。`luma run --via ssa|opt`(と `-interp`)。対象範囲はMIRと同じ |
| e-graph基盤 / 書換規則・抽出・`luma ir --egraph` | あり(M9、[ADR 0029](docs/adr/0029-m9-egraph-base.md)・[0031](docs/adr/0031-m9-egraph-rules.md)・[0032](docs/adr/0032-m9-egraph-cli.md)、暫定)。小さい純粋Int領域(定数・加減乗)だけ。規則12個・重み付き命令数でのコスト抽出・上限と適用理由のログ。`luma run --via egraph`。速度の最適性は主張しない。基準最適化との比較・採否判定: [教材](docs/lessons/m9-egraph.md)、[R002](docs/research/R002-egraph.md)、[ADR 0037](docs/adr/0037-m9-egraph-compare.md)・[0038](docs/adr/0038-m9-egraph-measurement.md)(暫定) |
| ネイティブバックエンド N1-0 / `luma native` / `luma native-asm` | あり(Issue #108、[ADR 0121](docs/adr/0121-native-backend-proposal.md)・[0122](docs/adr/0122-native-n1-0-runtime-choices.md)(暫定)、[教材](docs/lessons/native-n1-0.md))。x86-64 Linux の静的 ELF64 を、自前の命令エンコーダと自前の ELF 書出しだけで出力する(外部のアセンブラ・リンカ・libc・LLVM・FFI は使わない)。範囲は Int/Bool/Unit・四則・比較・`if`・`while`・関数呼出し。範囲外は `native: 未対応: <理由>`(終了コード2)、63 ビット超のあふれも未対応(終了コード2)。速度は未計測 |
| タスク など | 未実装 |

## 検証した環境

- Ruby 4.1.0 (x86_64-linux) / Bundler 4.1.2。`.ruby-version` に記録。テスト4332件・RuboCop・`--disable-gems` のCLIは4.1.0で確認した。3.2.3は従来の検証版で、この移行後は3.2.3で全体を確認し直していない(未確認)。
- 言語本体はRuby標準ライブラリ(`json`)のみ。詳細は [docs/dependencies.md](docs/dependencies.md)。

## 実行方法

```sh
# 言語本体: 通常のrubyだけで動く(bundle不要)
ruby -Ilib bin/luma tokens examples/arithmetic.lm
ruby -Ilib bin/luma tokens --json examples/arithmetic.lm
ruby -Ilib bin/luma ast examples/arithmetic.lm
ruby -Ilib bin/luma ast --json examples/arithmetic.lm
ruby -Ilib bin/luma run examples/arithmetic.lm
ruby -Ilib bin/luma hir examples/mir.lm
ruby -Ilib bin/luma ir examples/mir.lm
ruby -Ilib bin/luma run examples/mir.lm --via mir
ruby -Ilib bin/luma ir examples/opt.lm --ssa
ruby -Ilib bin/luma ir examples/opt.lm --opt
ruby -Ilib bin/luma run examples/opt.lm --via opt
ruby -Ilib bin/luma ir examples/egraph.lm --egraph
ruby -Ilib bin/luma run examples/egraph.lm --via egraph
ruby -Ilib bench/egraph_compare.rb examples/egraph.lm   # 基準とe-graphの比較表(--time で最適化時間も測る)
ruby --disable-gems -Ilib bin/luma tokens examples/arithmetic.lm   # gemなしスモーク
ruby --disable-gems -Ilib bin/luma run examples/arithmetic.lm

# 開発道具(Minitest / RuboCop)
bundle install
bundle exec ruby -Ilib:test test/run.rb              # 既定は機体のコア数ぶんの別プロセスへ分けて走らせる
LUMA_TEST_JOBS=1 bundle exec ruby -Ilib:test test/run.rb   # 分けずに1プロセス(従来どおり)。LUMA_DIFF_JOBS=N は差分テストの子プロセス数
bundle exec rubocop
bundle exec rake diff:short   # C0/C1 の差分テスト(短縮版。C1 が未対応の間は不合格。docs/lessons/sh2-diff-test.md)
bundle exec ruby -Ilib:test test/integration/sh3_core_diff_test.rb   # C0/C1 の `build` の差分テスト(docs/lessons/sh3-core.md)
bundle exec ruby -Ilib:test test/integration/sh3_verify_diff_test.rb   # C0/C1 の `verify` の差分テスト(docs/lessons/sh3-verifier.md)
bundle exec ruby -Ilib:test test/integration/sh3_collections_diff_test.rb   # 文字列・Bytes・配列・Map の差分テスト(docs/lessons/sh3-collections.md)
bundle exec ruby -Ilib:test test/integration/sh3_struct_enum_diff_test.rb   # 構造体・列挙型・case/in・try の差分テスト(docs/lessons/sh3-struct-enum.md)
bundle exec ruby -Ilib:test test/integration/sh3_generics_diff_test.rb   # ジェネリック関数・interface/impl の差分テスト(docs/lessons/sh3-generics.md)
bundle exec ruby -Ilib:test test/integration/sh3_defer_block_diff_test.rb   # defer・do ブロックの差分テスト(docs/lessons/sh3-defer-block.md)
bundle exec ruby -Ilib:test test/integration/sh3_loader_diff_test.rb   # Loader・Resolver(module・require)の差分テスト(docs/lessons/sh3-loader-resolver.md)
bundle exec ruby -Ilib:test test/integration/sh3_host_diff_test.rb   # Host 組込み host_*・std/io・std/file の require の差分テスト(docs/lessons/sh3-host-builtins.md)
```

sandbox等で `/var/lib/gems` へ書けない場合は `bundle config set --local path vendor/bundle` を使う(gitignore済み)。

stdoutが通常出力、診断はstderr。終了コード: 成功0、実行時trap1、コンパイル・CLI不正2。

## CI

[.github/workflows/ci.yml](.github/workflows/ci.yml) は2ジョブ。`quality` はGemfile.lockの開発依存で構文検査・テスト・RuboCopを実行し、`smoke` は外部gemなし(`--disable-gems`)で `tokens` と `run` を実行する。テストの所要時間の短縮(別プロセスへの分割、差分テストの並列化・打ち切り)と計測は [docs/test-time.md](docs/test-time.md)([ADR 0090](docs/adr/0090-test-time-reduction.md))。

## 教材

- [字句解析(M0)](docs/lessons/m0-lexing.md)
- [構文解析(M1)](docs/lessons/m1-parsing.md)
- [tokens / ast コマンド(M1)](docs/lessons/m1-ast-command.md)
- [ASTとParserをLumaで書く(SH2)](docs/lessons/sh2-parser.md)
- [SH2 完了報告(フロントエンドのLuma化)](docs/lessons/sh2-completion.md)
- [SH3 の最初の縦スライス(Int/Bool/Unit のコンパイルをLumaで書く)](docs/lessons/sh3-core.md)
- [SH3 の Verifier(バイトコードの実行前検証をLumaで書く)](docs/lessons/sh3-verifier.md)
- [SH3 の第2の縦スライス(文字列・Bytes・配列・Map のコンパイルをLumaで書く)](docs/lessons/sh3-collections.md)
- [SH3 の第3の縦スライス(構造体・列挙型・case/in・Option/Result・try のコンパイルをLumaで書く)](docs/lessons/sh3-struct-enum.md)([ADR 0100](docs/adr/0100-sh3-struct-enum-slice.md))
- [SH3 の第4の縦スライス(ジェネリック関数の単相化と interface/impl のコンパイルをLumaで書く。境界は未対応)](docs/lessons/sh3-generics.md)([ADR 0103](docs/adr/0103-sh3-generics-interface-slice.md))
- [SH3 の第4の縦スライス(defer と do ブロックのコンパイルをLumaで書く)](docs/lessons/sh3-defer-block.md)([ADR 0101](docs/adr/0101-sh3-defer-block-slice.md))
- [SH3 の Loader・Resolver(module・require・名前解決・決定的な展開順をLumaで書く)](docs/lessons/sh3-loader-resolver.md)([ADR 0102](docs/adr/0102-sh3-loader-resolver.md))
- [SH3 の Host 組込み `host_*` と std/io・std/file の require(組込みの署名・命令の表をLumaで書く)](docs/lessons/sh3-host-builtins.md)([ADR 0104](docs/adr/0104-sh3-host-builtins-and-stdlib-require.md))
- [評価(M2)](docs/lessons/m2-evaluation.md)

## 性能比較(開発道具)

大幅な性能低下がないことを確認する開発用スクリプト。言語本体は読み込まず、別プロセスで実行して壁時計時間を測る(各回の最小値を採用する)。

```sh
ruby bench/run.rb                          # 現在のツリーを測定してJSONを出力
ruby bench/run.rb --baseline-ref HEAD~1    # 指定refを基準に比べる(1.5倍超で終了コード1)
ruby bench/run.rb --skip-tests --runs 5    # テストを省き、5回測る
ruby bench/run.rb --baseline-ref HEAD~1 --gate-tests   # テストの所要時間も判定に含める
```

`luma run`/`exec` は、既定では YJIT を有効にしない(短いプログラムでは起動費用で遅くなる)。長く動くプログラムでは `LUMA_YJIT=1 ruby -Ilib bin/luma run FILE` で有効にできる(VM の実行が約2.7〜4倍、[docs/vm-performance.md](docs/vm-performance.md))。YJIT なしの Ruby では何もしない。

判定の対象は次の2つ。基準のrefにも、現在の同じ入力を与える。
- `bench/workloads/*.lm`: 固定のCPUワークロード(再帰呼出し、while)。内容を変えると基準との比較が無効になる。
- `examples/*.lm`: 基準と現在で共通のファイルだけを比べる。

テストスイートの所要時間(1件あたり)は参考値として表示する。重いテストの追加で増えるため、既定では判定に含めない。しきい値は `--threshold` で変えられる。
