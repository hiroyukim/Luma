# ADR 0060: ErrorKind の変種と IoKind・IoError・Error の実装(Issue #55、暫定)

日付: 2026-12-25 / 状態: 承認済み(2026-12-25、luma-cycleが自動承認。ユーザー委任。後から覆せる)。根拠: ADR 0056 決定1・2・7、ADR 0006、ADR 0025、ADR 0019。

## 背景
ADR 0056 は `IoKind`・`IoError` と、共通 `Error { kind: ErrorKind, message: String }` を決め、`ErrorKind` の変種は実装Issueで整理するとした。実装の制約として、**列挙型のコンストラクタはプログラム全体で1つの名前空間**で、同名の変種は `LUMA-T005` で拒否される。このため `ErrorKind` に `NotFound` などの `IoKind` と同名の変種を置けない。

## 暫定判断
1. **`ErrorKind` は `Io(IoKind)`・`Invalid`・`Failed` の3変種。** I/Oの種別は `Io(kind)` で包み、`IoKind` の8変種と1対1に対応させる(同名の変種を複製しない)。`Invalid` は入力が不正な呼出し(I/O以外)、`Failed` は分類しない失敗。I/O以外の用途は、必要が出た時に足す(足すのは互換性に影響する変更)。
2. **`IoKind`・`IoError`・`ErrorKind`・`Error` は `stdlib/error.lm` に置く。** `to_error` が `io.lm`、`ErrorKind` が `IoKind` に依存するので、`require` の循環を避けるため。`std/io`・`std/fs` はどちらも `std/error` を読む。
3. **`Std::IO.to_error(e)`** は `Error.new(kind: Io(e.kind), message: e.message)`。暗黙の変換は無い(`try` は `LUMA-T021` で `IoError` と `Error` の不一致を拒否する)。
4. **`Std::FS.read_text` の失敗**は `Error(kind: Io(Other), message: ...)`。Hostの失敗コードから `IoKind` への対応(`NotFound` など)は Host ABI の決定後(範囲外)。メッセージは従来と同じ。
5. **CLIの `Err` 表示**は `Error` の最後のフィールド(`message`)を使う(`kind` を先頭に足したため、`lib/luma/cli/execution.rb` を `fields.first` から `fields.last` に変更した。表示は不変)。
6. 注意(制約): `IoKind` の変種名(`Other`・`Closed` など)と `Invalid`・`Failed`・`Io` は、`std/error` を読むプログラムで予約される(同名の利用者の変種は `LUMA-T005`)。名前空間つきの変種は未導入のため。
7. 利用者の `case/in` には `else` を置く(変種の追加は互換性に影響する。ADR 0056 決定1)。教材に書いた。

## 影響
- 新しい診断codeは無い。コンパイラ本体は変更しない。既存テスト `stdlib_io_fs_m7_test` は、`Error` のフィールド位置の変更に合わせてメッセージの位置を更新し、`kind` の検査を足した(検査は弱めていない)。
