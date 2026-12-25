# ADR 0069: File 型と read_all・write_all・close_quietly、書出しバッファ(Issue #61 の最初の単位、SH1、暫定)

日付: 2026-12-25 / 状態: 承認済み(2026-12-25、luma-cycleが自動承認。ユーザー委任。テスト3037件・RuboCop指摘なし、性能: 固定ワークロード比1.02、examples比0.71。元の記述: 実装 Issue #61 の設計判断。後から覆せる)。ADR 0065 決定1〜3、ADR 0056・0064(契約)、ADR 0066(Host の fd 操作)を、`File` 型としてLumaで実装する。`docs/spec/self_hosting.md`(v0.2)の未決事項(10節)は確定していない。

## 範囲
Issue #61 は大きいので、縦に完成する最初の単位だけを実装した。
- 実装した: (a) 種別コードから `IoKind` への対応と `Result[..., IoError]` の組立て、(b) `File` 型が `Reader`・`Writer`・`Closer` を `impl`、(c) `read_all`・`write_all`・`close_quietly`(`File` 専用)、(d) 書出しバッファ `BufWriter`(Luma側。Hostはバッファしない)。すべて `stdlib/file.lm`(`require "std/file"`)。
- 今回やらない(Issue #61 に残す): `read_line`、`Std::FS.read_text` の置換、`Std::IO.puts` の置換、札方式(`host_read_text`・`host_take_text`・`host_error_message`)・`host_write_line`・`Host::Console`・`Host::TextFiles` の廃止、ADR 0025 の上書き。既存はそのまま動く。

## 決定(ADR 0065 の通り。新しい組込み・構文・診断codeは足さない)
- `struct File { fd: Int, state: Array[Int] }`(`state = [閉じたか(0/1)]`)。構造体のフィールドは再代入できない(10節の未決)ので、可変な状態は配列に持つ(`Std::Mem` と同じ)。フィールド書込みの構文や型パラメータ制約には依存していない。
- `Std::File.kind_of_code(code)`: 1〜8 を `IoKind` の順序(NotFound、PermissionDenied、InvalidInput、InvalidData、UnexpectedEof、WriteZero、Closed、Other)へ。範囲外は `Other`。`Std::File.io_error(result)` は Host の負の戻り値 `-r` から `IoError`(メッセージは `host_take_error_message()` を失敗の直後に取り出す)を作る。
- `Std::File.open(path, mode): Result[File, IoError]`(mode 0=読み、1=書き、2=追記)。
- `File` の `read(max)`: `max <= 0` は `InvalidInput`。0 バイトは `Ok(None)`(EOF。Host は EOF の後も 0 を返すので `None` が続く)。`Ok(Some(bytes))` は 1〜max バイト。`write`: Host の戻り値(0〜長さ)をそのまま返す(進捗0は `Ok(0)`。`WriteZero` にするのは `write_all`)。`close`: 2回目は `Err(Closed)`。
- `Std::File.write_all`: 残りを反復して書く。進捗0(長さが正の入力に0)は最初の1回で `Err(WriteZero)`。`write` の失敗はそのまま返し、届いた分は残る。長さ0の入力は Host を呼ばずに成功。`read_all`: EOF まで反復(1回 4096 バイトまで要求)。失敗は、それまでのバイトを捨てて `Err`。`close_quietly`: `close` の失敗を捨てる(`defer do ... end` の中で使う)。
- `BufWriter`(`Std::File.buffered(file, capacity)`): `Writer` と `Closer` を `impl`。`write` は、溜めた分と合わせて `capacity` を超えるなら、先に溜めた分を流してから受け付ける(順序は保つ)。`capacity` 以上の大きさの入力は溜めずに直接書く。流す途中の失敗は返し、その `write` の入力は受け付けない。`Std::File.flush`・`Std::File.pending`(流していないバイト数)。`close` は、流して(失敗しても)ファイルを閉じ、流す失敗があればそれを、なければ close の結果を返す。

## 暫定判断(後から覆せる)
1. **閉じた後の `read`・`write`(ADR 0064・0065 で未決)は `Err(Closed)`。** Host は呼ばない(閉じた fd の番号が再利用されても、別のファイルを読み書きしない)。検査の順は、閉じたか → `max` の範囲(Host の fd 操作と同じ順。ADR 0066 判断3)。つまり閉じた `File` への `read(0)` は `Closed`。`BufWriter` は、中の `File` が閉じていれば `write`・`close` が `Err(Closed)`。長さ0の入力の `write_all` は、Host を呼ばず `write` も呼ばないので、閉じていても `Ok`(0バイトを書くだけの呼出しを失敗にしない)。`Std::Mem` の型(閉じた後も受け付ける。ADR 0064 判断5)は変えない。
2. **Host の `close` が失敗しても、`File` は閉じたものとして扱う**(2回目は `Closed`)。理由: 失敗した close の後で fd を再び使えるとは限らず、再試行で別の fd を閉じる危険があるため。
3. **`BufWriter` の `capacity` が1未満なら1にする。** 0バイトのバッファは意味がなく、0で除算などをしないため。
4. **`flush` が失敗したとき、届いた分だけをバッファから除き、残りは保つ。** 次の `flush`・`close` で再び試せる。部分書込み(`write_chunk` が小さい場合)は反復して全部流す。
5. **`File` 型の名前は、`std/file` を読むプログラムで予約される**(`File`・`BufWriter`・`Progress` は構造体名、`T005`)。インターフェース名が型として使えない(T067)ため、`read_all` などは `File` 専用で、`Reader`/`Writer` を受ける合成は #36 の後。
6. **モジュール名を `Std::File` にした。** 構造体 `File` と同名だが、名前空間が別で衝突しない(テストで確認)。
7. `main` の途中のブロック式の `return` や `case` を式として使う書き方は、既存の機能(新しい構文ではない)。

## 検証方針(テスト)
`test/unit/file_type_test.rb`: 偽I/O(`ProbeFS`、`test/file_type_helpers.rb`)で、部分read・部分write・EOF・進捗0・失敗(部分成功の後の失敗を含む)・閉じ忘れを検査。すべて参照評価器・VM・`--gc-stress` のVMの3つで、標準出力・ファイルの中身・書込み回数・閉じ忘れが一致することを確かめる。固定seed(61)のバッファ書出し→読戻しの差分テスト。`test/integration/file_type_cli_test.rb`: `--disable-gems` の別プロセスで実ファイル(一時ディレクトリ)。

## 範囲外・制約
- MIR化は範囲外(`luma ir` は H001)。
- `Reader`/`Writer` を型として受ける合成(`copy`、`BufReader[R]`)は #36 の後。`read_line` は Issue #61 の次の単位。
- `Std::Path`・JSON・HTTP・ディレクトリ列挙・時計は範囲外。

## 影響
- 追加: `stdlib/file.lm`、`examples/file/main.lm`、テスト、教材 `docs/lessons/sh1-file.md`。README の機能表。
- 新しい診断codeは無い。既存の `Std::FS`・`Std::IO`・札方式・`Host::Console`・`Host::TextFiles` は変更しない。
