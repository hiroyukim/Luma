# ADR 0056: IoError・Reader・Writer・Closer の契約(Issue #35)

日付: 2026-12-25 / 状態: 承認済み(2026-12-25、ユーザーが案Bと各論点の推奨既定値の採用を指示)。**決定のみ。実装は含まない。** 実装は、この決定の後に別Issueとして起票する。

## 背景
Issue #35(`needs-decision`)は、標準の Reader/Writer/IoError の型と契約を決める。根拠は設計書9節(Reader/Writer の目標契約)、8節(部分read/write、進捗0、EOF と失敗の区別)、ADR 0006 項目4、ADR 0025(範囲外とした項目)、ADR 0026(インターフェース)。セルフホスト仕様(`docs/spec/self_hosting.md`、草案)のSH1の前提でもある。

実装の現状から分かっていること(決定の前提):
- ADR 0006 は共通 `Error` を「種別(kind)とメッセージだけを持つ構造体」と決めたが、`stdlib/error.lm` の `Error` は `message` だけである(ADR 0025 が `kind` を保留した)。
- インターフェース名は型として使えない(T067、ADR 0026)。このため `copy(r: Reader, w: Writer)` のような合成は、型パラメータ制約(#36)が決まるまで書けない。
- `try` は `Err` の型が戻り型の `Err` の型と同じであることを要求する(ADR 0019)。

## 決定(案Bを採用)

### 1. 型
- `IoKind`: 値を持たない列挙型。変種は **`NotFound`、`PermissionDenied`、`InvalidInput`、`InvalidData`、`UnexpectedEof`、`WriteZero`、`Closed`、`Other`**。
- `IoError`: 構造体 `IoError { kind: IoKind, message: String }`。
- `TimedOut` と `Canceled` は、M10 の `Context`(#46)が決まってから足す。`Interrupted` は、Host ABI が失敗を返す方式(`self_hosting.md` 10節の未決事項4)を決めるときに扱う。
- 注意: 列挙型の `case/in` は網羅性を検査するので、`IoKind` に変種を足すと、`else` を持たない既存の `case/in` が型検査で拒否される。利用者の `case/in` には `else` を置くことを、教材と標準ライブラリの方針にする。変種の追加は、互換性に影響する変更として、ADRに記録する。

### 2. 共通 `Error` との関係
- 共通 `Error` を、ADR 0006 のとおり、`Error { kind: ErrorKind, message: String }` に揃える(現在の `message` だけの定義は、実装 Issue で拡張する)。`ErrorKind` の変種は、この ADR では決めない(実装 Issue で、`IoKind` に対応する変種と、I/O以外の用途を、整理する)。
- `IoError` から `Error` への変換は、明示の関数 `Std::IO.to_error(e: IoError): Error` を1つだけ提供する。暗黙の変換は導入しない(`try` は同じ `Err` の型を要求する)。

### 3. `Reader`
- インターフェース `Reader`。メソッドは `read(max: Int): Result[Option[Bytes], IoError]`(`self` は暗黙、ADR 0016 の記法に従う)。
- `max <= 0` は、trap ではなく `Err(IoError(kind: InvalidInput, ...))` を返す。
- `None` は EOF。`Some` は1〜`max` バイト。EOF の後の呼出しは、`None` を返し続ける。
- 生の read が部分成功の後に失敗した場合、得たバイトを返し、保留した失敗を次の呼出しで返す(設計書9節)。実装ごとに同じ規則を守る。
- EOF は、`UnexpectedEof` ではない。`UnexpectedEof` は、決まった長さを読むはずが足りなかったとき(例: 将来の `read_exact`)に使う。

### 4. `Writer`
- インターフェース `Writer`。メソッドは `write(bytes: Bytes): Result[Int, IoError]`。戻り値は、書いたバイト数(0〜`bytes` の長さ)。部分書込みを許す。
- `write_all` は、残りを反復して書く。**進捗0(長さが正の入力に対して0を返す)を、最初の1回で `Err(IoError(kind: WriteZero, ...))` にする。** 無限反復しない。

### 5. `Closer`
- インターフェース `Closer`。メソッドは `close(): Result[Unit, IoError]`。2回目以降の `close` は `Err(kind: Closed)`。
- `defer` の本体は `Unit` で、`try` を使えない(ADR 0020・0040)。そのため、`close` の失敗は、`defer` の中では扱えない。`defer` で使うために、失敗を捨てることを名前で示す `close_quietly` を別に用意する(失敗を捨てる仕様を、名前に出す)。

### 6. 契約テスト
任意の Reader/Writer 実装に対して実行できる共通の契約テスト(EOF、保留エラー、進捗0、`max <= 0`、`close` の2回目)を、対象言語で書く。実装ごとに、同じテストを通す(設計書8節)。

### 7. 変換の使い方
`main: Result[Unit, Error]` では、`Std::IO.to_error(e)` で変換する。`try(Std::IO.read(...))` を、そのまま使えるのは、戻り型の `Err` が `IoError` の関数だけ。

## 依存と未決のまま残る点
- **`Std::Bytes` の API(部分列・連結)が先に必要。** `write_all` が、残りのバイトを切り出すため。`self_hosting.md` の10節の未決事項2と同じで、別の決定が要る。
- **`Reader`/`Writer` を使う合成(`copy`、`BufReader[R]`、`write_all(w: Writer, ...)` など)は、#36(型パラメータ制約)を待つ。** それまでは、具体型(`File`、メモリ上のバッファ)ごとに書く。
- `Error` の `ErrorKind` の変種、`Interrupted`、`TimedOut`、`Canceled` は、未決。
- Host の失敗コードから `IoKind` への対応表は、Host ABI の決定(`self_hosting.md` 6節・10節)と合わせて決める。
- 設計書9節は「型・インターフェース導入時に正式構文を確定する」としている。この ADR で契約の形を決めたので、設計書の該当節の更新が必要。**`docs/spec/` の更新は、この ADR では行わない。** 別途、依頼を立てる。

## 決定後に起票する実装 Issue(案。まだ起票しない)
1. `IoKind`・`IoError`・`Error` の拡張(`kind` の追加)・`to_error`。
2. `Reader`/`Writer`/`Closer` のインターフェースと契約テスト(`Std::Bytes` の決定が先)。
3. Host の fd 操作(`open/read/write/close`)と偽I/O(`self_hosting.md` 6節に依存)。
4. 具体型 `File` の `Reader`/`Writer`/`Closer`、`read_all`/`write_all`/`read_line`、`close_quietly`。
5. 既存の `Std::FS.read_text` の札方式(ADR 0025)の置換(`self_hosting.md` の SH1)。

## 影響
- Issue #35 の決定を記録する。Issue の `needs-decision` ラベルと、クローズの扱いは、この ADR では変えない(Issue への決定の記録は、ユーザーの指示を待つ)。
- 新しい診断codeは作らない。実装・テスト・教材は、後続の Issue で行う。
