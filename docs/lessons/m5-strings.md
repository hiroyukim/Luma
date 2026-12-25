# M5: 文字列リテラル・補間・バイト長とスカラー値数

## 解く問題と理論用語
文字列は「字句の中に式が入れ子になる」最初の構文。`"a#{1 + 2}b"` の `1 + 2` は通常の式で、Lexerは文字列のモード(`:string`)と式のモード(`:code`)をスタックで切り替える(入れ子の字句解析)。評価は左から右で、各部分を**表示変換**(`Int` は10進、`Bool` は `true`/`false`、`Unit` は `()`)してから連結する。

また `String` は不変UTF-8文字列で、`Bytes` は別の型。長さには2種類ある。

- バイト長(`bytesize`): UTF-8の符号化後のバイト数。Span(ソース位置)も同じ単位。
- Unicodeスカラー値の数(`scalar_count`): コードポイントの数。結合文字や絵文字の並びは、画面上で1文字に見えても複数に数える。**「文字数」とは呼ばない**。

## 小さい入力と変換
`"a#{1 + 2}b"` の `luma tokens`(抜粋)。`[開始,終了)` はバイト位置。

```
STRING_BEGIN 1:1 [0,1) "\""
STRING_TEXT 1:2 [1,2) "a"
INTERP_BEGIN 1:3 [2,4) "\#{"
INTEGER   1:5 [4,5) "1"
...
INTERP_END 1:10 [9,10) "}"
STRING_TEXT 1:11 [10,11) "b"
STRING_END 1:12 [11,12) "\""
```

`luma ast`: `Program(Interp(Str("a"), Add(Int(1), Int(2)), Str("b")))`。

`luma run --trace`(命令実行後の値スタック)。

```
0000 CONST 0    => [a]
0001 CONST 1    => [a, 1]
0002 CONST 2    => [a, 1, 2]
0003 ADD        => [a, 3]
0004 TO_S       => [a, 3]      # Int を String へ
0005 CONST 3    => [a, 3, b]
0006 CONCAT 3   => [a3b]       # 積んだ順に3個を連結
```

エスケープは `\n \t \r \" \\ \#`。`"\#{x}"` は補間にならず、文字列 `#{x}` になる。`#` が `{` に続かないなら普通の文字。

## 対応するクラス・メソッド
| 理論・概念 | 実装 |
|---|---|
| 入れ子の字句解析(モードのスタック) | `Luma::Lexer::Strings`(`@modes`、`@open`) |
| エスケープの検証(Lexer)と復号(Parser) | `Lexer::Strings#check_escape`、`Parser::Primaries#decode_text` |
| 補間を含む文字列のAST | `AST::Str`、`AST::Interp`(`lib/luma/ast/text.rb`) |
| 表示変換できる型の検査 | `TypeChecker::Expressions#check_interpolation`、`Builtins::DISPLAYABLE` |
| 補間の命令列(左から右) | `Compiler::Text#emit_interpolation`(`TO_S`、`CONCAT n`) |
| StringとBytesの型区別 | 型検査、`Bytecode::Verifier::Effects#text_op` |
| 評価器とVMで共有する実装 | `Luma::Builtins`(`display`、`concat`、`apply`) |

最小API(名前は暫定、ADR 0012): `bytesize(s)`、`scalar_count(s)`、`to_bytes(s)`、`byte_length(b)`。

## 実行コマンドと期待結果
```sh
ruby -Ilib bin/luma run examples/strings.lm      # => 34
```
`examples/strings.lm` の `"こんにちは, 世界!"` は、バイト長24、スカラー値数10なので、合計34。`"e\u0301"`(`e` と結合アクセント)は、バイト長3、スカラー値数2(画面上は1文字)。

意図的な失敗例。

```
"a\q"                              # LUMA-L004 未知のエスケープ(位置は \q)
"abc                               # LUMA-L003 文字列が閉じていない
b: Bytes = "a"                     # LUMA-T001 StringとBytesは別の型
"#{to_bytes("a")}"                 # LUMA-T001 Bytesは補間できない
```
Verifierも型を追跡するので、手書きのバイトコードで `STR_TO_BYTES` の結果を `STR_BYTESIZE` に渡すと LUMA-V012 で実行前に拒否される。

## 実装の制約と次に発展させる点
- 連結演算子 `+`、比較、添字、スライス、複数行文字列、`Bytes` リテラルは未対応。
- 値はRubyの文字列のままで、自作ヒープ・GCへの載せ替えは別Issue。
- 次は `Array[T]` と構造体(ADR 0006の添字とジェネリクス型適用の曖昧さの決定が先)。

## Bytes と String の変換と部分列(Issue #53、ADR 0062、暫定)
**バイトと文字の区別。** `Bytes` は0〜255の並び、`String` はUTF-8として正しいバイト列。どちらも不変で、`bytes_slice`・`bytes_concat` は**新しい値へコピー**する(費用は長さに比例)。ループの中で `bytes_concat` を繰り返すと全体で2乗の費用になるので、`Array[Int]` に `push` して最後に `bytes_from_array` で一度に作る。

| 組込み | 型 | 失敗 |
|---|---|---|
| `bytes_get(b, i)` | `(Bytes, Int): Int`(0〜255) | 範囲外は trap `LUMA-R006` |
| `bytes_slice(b, start, len)` | `(Bytes, Int, Int): Bytes` | `0 <= start`、`0 <= len`、`start + len <= 長さ` を外れると `LUMA-R006` |
| `bytes_concat(a, b)` | `(Bytes, Bytes): Bytes` | なし |
| `bytes_from_array(xs)` | `(Array[Int]): Bytes` | 要素が0〜255でないと `LUMA-R007` |
| `string_from_utf8(b)` | `(Bytes): Option[String]` | 不正なUTF-8は `None`(trapにしない) |

**失敗の区別(設計書3.4節)。** プログラムの誤り(範囲外、バイトの範囲違反)はtrap、予期できる外部入力の失敗(不正なUTF-8)は値(`None`)。呼出し側が `IoError(kind: InvalidData)` などへ変える。不正とみなす列は、過長な符号(`C0 80`、`E0 80 AF` など)、サロゲート(`ED A0 80`〜`ED BF BF`)、U+10FFFF を超える列(`F4 90 80 80`)、途中で切れた列、孤立した継続バイト、`FF`。

```ruby
def decode(b: Bytes): Int
  case string_from_utf8(b)
  in Some(s)
    scalar_count(s) * 1000 + bytesize(s)
  in None
    0 - 1
  end
end
def main: Int
  b = to_bytes("aあ")                  # 61 E3 81 82 の4バイト、スカラー値は2個
  decode(b) * 10 + decode(bytes_slice(b, 0, 2))   # 先頭2バイトは「あ」の途中で切れていて None(-1)
end
```
```sh
ruby -Ilib bin/luma run 上の例.lm       # => 20039  (2004 * 10 - 1)
```
意図的な失敗例。

```
bytes_get(to_bytes("ab"), 2)               # LUMA-R006(trap、終了コード1。位置は呼出し式)
bytes_from_array([1, 256])                 # LUMA-R007
to_bytes("a") == to_bytes("a")             # LUMA-T001 Bytes に == は使えない(内容比較は Lumaで書く)
```
対応するコード: 範囲とUTF-8の規則は `Builtins::ByteFunctions`(参照評価器とVMが共有)、命令は `BYTES_GET`・`BYTES_SLICE`・`BYTES_CONCAT`・`BYTES_FROM_ARRAY`・`STR_FROM_BYTES`(VMは `VM::BytesOps`、型の流れの検査は `Verifier::BytesEffects`)。

制約: MIR対応は未実装(`luma ir` は LUMA-H001)。`Std::Bytes`・`Std::Text` は別Issue。`find`・`split` などはこれらの組込みの上にLumaで書く方針。
