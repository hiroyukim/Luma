# ADR 0065: 最小Host ABI とセルフホストの進め方(Issue #57、案A、暫定)

日付: 2026-12-25 / 状態: 承認済み(2026-12-25、ユーザーが案Aと、決定2〜4を推奨どおり記録するよう指示)。**暫定判断**として記録し、後から覆せる。**決定のみ。実装は含まない。** `docs/spec/self_hosting.md` の承認は、この ADR とは別で、v0.2 の更新後にユーザーが行う。

## 背景
Issue #57 は、セルフホスト(SH0/SH1)の前提となる、最小 Host ABI の戻り値の表現・名前・操作の集合と、`docs/spec/self_hosting.md`(草案)の承認を決める。根拠は `self_hosting.md` 6節・10節の未決事項4〜7、ADR 0056(IoError・Reader・Writer)、ADR 0025(札方式)。

## 実装の現状(確認済み。2026-12-25)
- 組込み関数は、`Option[T]`(`pop`、`string_from_utf8`)や `Array[Int]`(`byte_array`)を返せる(ADR 0059・0062)。「組込みは単純な値だけを返す」という制約は、すでに緩んでいる。
- 現在のファイル読込みは札方式(`host_read_text`・`host_take_text`・`host_error_message`、ADR 0025)。標準出力は `host_write_line`(`Host::Console`)。
- `IoKind` は8変種(ADR 0056・0060)。Host の失敗から種別への対応は、この ADR と合わせて決めることになっていた。
- `Host::Resources`(ADR 0020)は、資源の台帳として、閉じていないハンドルの close を R005 で扱う。

## 決定

### 1. 戻り値の表現(案Aを採用)
- 失敗しうる Host 操作は `Int` を返す。**0以上が成功**(値または個数)、**負が失敗**で、`-r` が失敗の種別コード。
- 失敗のメッセージは `host_take_error_message(): String` で、1回だけ取り出す(取り出すと消える)。`Bytes` の結果は `host_take_bytes(): Bytes` で、1回だけ取り出す。取り出す前に別の Host 操作を呼ぶと、保留中の値は捨てられる(協調的な実行では、操作の直後に取り出す)。
- 種別コードは `IoKind` の順序に揃える: 1 `NotFound`、2 `PermissionDenied`、3 `InvalidInput`、4 `InvalidData`、5 `UnexpectedEof`、6 `WriteZero`、7 `Closed`、8 `Other`。Host が実際に返すのは 1・2・3・7・8 だけ。4・5・6 は Luma 側が作る。
- コードから `IoKind` への対応と、`Result[..., IoError]` の組み立ては、Luma で書く(ロジックは Luma、CLAUDE.md第8節)。
- 失敗は trap にしない(CLAUDE.md第6節)。

### 2. SH0 の操作の集合(最小)
| 操作 | 型 | 規則 |
|---|---|---|
| `host_open(path: String, mode: Int): Int` | fd | mode は 0=読み、1=書き(作成して切詰め)、2=追記 |
| `host_read(fd: Int, max: Int): Int` | 読んだバイト数 | 0 は EOF。`max <= 0` は `InvalidInput`。バイト列は `host_take_bytes()` で取り出す |
| `host_write(fd: Int, bytes: Bytes): Int` | 書いたバイト数 | 部分書込みを許す(0〜長さ)。Ruby 版の Host は、通常、全部書く |
| `host_close(fd: Int): Int` | 0 | 閉じた fd の再 close は `Closed`。fd の台帳は `Host::Resources` の仕組みを再利用し、閉じ忘れは偽I/Oのテストで検出する |
| `host_args(): Array[String]` | 引数 | `luma exec prog.lbc -- a b` の `--` の後。プログラム名は含めない |
| `host_take_error_message(): String`・`host_take_bytes(): Bytes` | | 上記の取り出し |
- fd の 0・1・2 は、標準入力・標準出力・標準エラーとして、あらかじめ開いている。
- **削る(SH0 に含めない)**: `exit`(`main` が `Result[Unit, Error]` を返し、`Err` は終了コード1で足りる)、`env`、`stat`(存在確認は `open` の `NotFound` で足りる)。時計は M12 で別に決める。 **注記(2026-12-26): `exit` は、SH2 の #62 で終了コード2が必要と分かり、ADR 0073 で `host_exit(code)` を足すことにした(実装は ADR 0074)。この行の `exit` の扱いは、ADR 0073 が上書きする。**
- 書出しのバッファは Luma 側(`BufWriter`)で持つ。Host はバッファしない。
- 名前は暫定(stdlib の中での使用を想定、`host_*`)。

### 3. 置き換えの手順
`File` 型と `read_all`/`write_all`/`read_line` を Luma で実装した後、札方式(`host_read_text`・`host_take_text`・`host_error_message`)、`host_write_line`、`Host::Console`、`Host::TextFiles` を、新しい ADR で廃止する。**それまでは、現在の動作を保つ。** ADR 0025 の該当項は、その ADR で上書きする。

### 4. 草案10節の残り
- **固定点の検査(未決事項5)**: SH3 が動いて、時間を計測してから決める。それまで CI に入れない。
- **進め方(未決事項6)**: M10〜M13(並行・並列・エフェクト)はコンパイラが使わないので、SH0〜SH3 を並行して進める。SH4(採用済み全機能)は M13 の後。
- **成果物の信頼(未決事項7)**: C0(Ruby製)を、常に基準として残し、再生成できる状態を保つ。`.lbc` の種(バイナリ)はコミットしない。固定点の一致(C2==C3)と、C0 との差分テストの両方を、完了条件にする。

## 依存と未決のまま残る点
- `host_args` を使うには、`luma exec` に引数を渡す CLI の変更が必要。利用者向けの変更なので、実装 Issue の受け入れ条件で確認する。
- `Array[String]` を返す組込みの実装(ヒープ上の文字列の配列を作る)は、実装 Issue で確認する。
- 閉じた後の `read`・`write`(ADR 0064 で未決)の扱いは、`File` 型の実装で決める。
- 保留中の値(`host_take_*`)の寿命と、タスク間の共有(M10)は、M10 の前に再確認する。
- 時計、ネットワーク、ディレクトリ列挙は、M12 で別に決める。
- `self_hosting.md` の承認は、v0.2 の更新後に、ユーザーが行う。承認までは、SH0〜SH4 の実装に着手しない。

## 決定後に起票する実装 Issue(案。まだ起票しない。`self_hosting.md` の承認が先)
1. Host の fd 操作・`host_args`・取り出し関数、偽I/O、`Host::Resources` の再利用、単体テスト(部分read/write、EOF、進捗0、失敗が値、close漏れ)。
2. `luma exec` への引数の受け渡し(`--` の後)。
3. SH0: 決定的な `.lbc` 出力(C0)、`bootstrap/` の手順、`docs/selfhost/status.md`、`luma exec` が Ruby製コンパイラ部品を読み込まない検査。
4. `File` 型(`Reader`/`Writer`/`Closer` を `impl`)、`read_all`/`write_all`/`read_line`、`close_quietly`、`Std::FS.read_text` の置換、札方式の廃止(SH1)。

## 影響
- Issue #57 の決定を記録する。`needs-decision` ラベルとクローズの扱いは、この ADR では変えない(`self_hosting.md` の承認が済むまで、開いたままにする)。
- ADR 0025 の札方式は、SH1 で上書きする(それまで有効)。
- `docs/spec/self_hosting.md` を v0.2 に更新する(同じ作業で行う)。設計書は、この ADR では更新しない。
