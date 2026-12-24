# M0: ソース位置と字句解析の土台

## 解決する問題
診断やtraceはソース位置が正確でないと意味を追えない。M0では「バイト位置(Span)」と「表示位置(行・列)」を分け、日本語を含む入力でも位置がずれない土台を作る。理論用語: 字句解析(lexing)、トークン、半開区間。

## 入力と変換
`examples/arithmetic.lm`:

```
# 算術式の例
1 + 2 * 3 # 日本語コメント
```

```sh
ruby -Ilib bin/luma tokens examples/arithmetic.lm
```

```
NEWLINE   1:8 [17,18) "\n"
INTEGER   2:1 [18,19) "1"
PLUS      2:3 [20,21) "+"
...
EOF       3:1 [52,52) ""
```

1行目は日本語を含むため、改行はバイト17だが列は8になる(列はUnicodeスカラー値単位)。コメントは捨てるが改行は残す。符号と整数は別トークン(`-12` は MINUS, INTEGER)。

## 対応する実装
| 概念 | クラス |
|---|---|
| 入力ファイル | `Luma::SourceFile`(行開始バイト位置、`location`) |
| 半開区間 | `Luma::Span` |
| 字句 | `Luma::Token` / `Luma::Lexer` |
| 利用者向けエラー | `Luma::Diagnostic` / `Luma::CompileError` |
| ファイル読込み | `Luma::Host::FileSystem`(CLIから注入) |

## 失敗例
```sh
printf '1 @ 2' > /tmp/bad.lm && ruby -Ilib bin/luma tokens /tmp/bad.lm
# /tmp/bad.lm:1:3: error[LUMA-L002]: unexpected character "@"   (stderr, 終了コード2)
```
不正UTF-8は `LUMA-L001`。

## 制約と次
継続行(括弧内・演算子直後の改行)はParserの責務でM1。`luma ast` は未対応。
