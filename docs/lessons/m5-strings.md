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
