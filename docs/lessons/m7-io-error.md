# M7: IoKind・IoError・Error と明示の変換 to_error

## 解決する問題と理論用語
失敗には「予期できる失敗(値)」と「プログラムのバグ(trap)」がある。予期できる失敗は `Result` の `Err` で返し、**種別(kind)とメッセージ**を持たせると、呼出し側は種別で分岐できる。I/O専用の `IoError` と、標準ライブラリ共通の `Error` を分け、`IoError` から `Error` への変換は**明示の関数**にする。暗黙の変換があると、`try` が伝播する `Err` の型が見えなくなるため。根拠は ADR 0056・0006・0019、暫定判断は ADR 0060。

## 小さい入力例と変換前後
```ruby
require "std/io"

def main: Result[Unit, Error]
  Err(Std::IO.to_error(IoError.new(kind: Closed, message: "already closed")))
end
```
```sh
ruby -Ilib bin/luma run prog.lm   # stderr: error: already closed、終了コード 1
```
変換: `IoError(kind: Closed, ...)` は `Error(kind: Io(Closed), message: ...)` になる(`ErrorKind` は `Io(IoKind)`・`Invalid`・`Failed`)。

意図的な失敗例: `Result[Int, IoError]` を返す関数を、`main: Result[Unit, Error]` の中で `try(f())` すると `LUMA-T021`(`Err` の型が違う)。`to_error` で変換するか、戻り型を `IoError` にする。

## 理論がどのクラス・メソッド・データ構造に対応するか
| 理論 | 実装 |
|---|---|
| 値を持たない列挙型 | `stdlib/error.lm` の `enum IoKind`(8変種) |
| 種別+メッセージの構造体 | `struct IoError`、`struct Error`(`kind: ErrorKind`) |
| 明示の変換 | `stdlib/io.lm` の `Std::IO.to_error` |
| 失敗は値 | `Std::FS.read_text` の `Err(Error(kind: Io(Other), ...))` |

## `case/in` には `else` を置く
`IoKind` と `ErrorKind` は、将来、変種が増える(`TimedOut`・`Canceled` など)。列挙型の `case/in` は網羅性を検査するので、`else` が無い分岐は、変種の追加で型検査エラー(`LUMA-T016`)になる。標準の列挙型を `case/in` するときは `else` を置く。
```ruby
case e.kind
in NotFound
  ...
else
  ...
end
```

## 実装の制約と次に発展させる点
- 列挙型のコンストラクタは全体で1つの名前空間のため、`ErrorKind` は `IoKind` と同名の変種を持てない(`Io(IoKind)` で包む)。
- Hostの失敗コードから `IoKind` への対応(`NotFound` など)は未対応。`read_text` の失敗は `Io(Other)`。
- 次: `Reader`/`Writer`/`Closer`(別Issue)、`TimedOut`・`Canceled`。
