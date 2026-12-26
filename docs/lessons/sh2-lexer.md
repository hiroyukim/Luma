# 教材: LexerをLumaで書く(SH2、Issue #65、ADR 0077)

## 解決する問題と理論用語
字句解析(lexing)は、ソースのバイト列を**トークン**(種別・元のテキスト・位置)の列にする工程。C0(Ruby製)の Lexer を Luma に書き直し、`tokens`・`tokens --json` の出力が**バイト一致**することで、Luma でコンパイラのフロントエンドが書けることを確かめる(セルフホストの第一歩)。要点は3つ。
- **Span はUTF-8のバイト位置の半開区間**。行・列は表示用で、列は Unicode スカラー値の数(バイト数でも見た目の幅でもない)。
- **NEWLINE は捨てずに保持**する(継続行の扱いは Parser の責務)。CRLF は2バイトで1トークン。
- **状態を持つ工程を、構造体のフィールド書込みなしで書く**(#33 は未決)。ここが Lumaの制約が見える所。

## 小さい入力例と変換前後
```
x = 1 + "あ#{y}"
```
```
IDENTIFIER 1:1 [0,1) "x"
ASSIGN    1:3 [2,3) "="
INTEGER   1:5 [4,5) "1"
PLUS      1:7 [6,7) "+"
STRING_BEGIN 1:9 [8,9) "\""
STRING_TEXT 1:10 [9,12) "あ"
INTERP_BEGIN 1:11 [12,14) "\#{"
IDENTIFIER 1:13 [14,15) "y"
INTERP_END 1:14 [15,16) "}"
STRING_END 1:15 [16,17) "\""
EOF       1:16 [17,17) ""
```
「あ」は3バイト(Span は [9,12))だが、列は1つ進むだけ(10 → 11)。文字列は `STRING_BEGIN`・`STRING_TEXT`・`INTERP_BEGIN` ... `STRING_END` に分かれ、`#{ }` の中は通常のコードとして字句解析する(入れ子の文字列も可)。

## どのクラス・メソッド・データ構造に対応するか
| 理論 | C0(Ruby) | C1(Luma) |
|---|---|---|
| トークン型 | `Symbol`(`:plus`) | `enum TokenType`(`TkPlus` ...。`compiler/token.lm`) |
| トークン | `Token = Struct.new(:type, :lexeme, :span)` | `struct Token`(不変) |
| 走査位置 | `pos = scan_one(bytes, pos, out) while ...` | `while` と `pos = scan_one(st, pos)`(`compiler/lexer.lm`) |
| 文字列の入れ子 | `@modes`・`@open`(インスタンス変数のスタック) | `LexState` の中の `Array[Int]`(`push`・`pop`・添字) |
| 字句エラー | `raise CompileError`(例外で巻き戻す) | 診断を `errs` に積み、位置を本文の終わりへ進めてループを終える。結果は `enum LexResult`(`LexOk`・`LexFail`) |
| 行・列 | `source.location(offset)` | 本文を1回だけ走査して全トークン分(`compiler/token_print.lm`) |
| Ruby の `inspect` | `lexeme.inspect` | `compiler/inspect.lm`(同じ規則を手で書く) |

## Lumaでの状態の持ち方(Ruby版との比較)
Ruby版は、`@modes` を `push`/`pop` し、`@open` を読み、例外で一気に抜ける。Luma では次の3つの形で同じことをする。
1. **ローカル変数のループ**: 走査位置 `pos` は `pos = scan_one(st, pos)` と、「次の位置を返す関数」で進める。
2. **Array を状態の入れ物にする**: `LexState` のフィールド(`modes`・`opens`・`out`・`errs`)は、作った後に差し替えない。中身だけを `push`・`pop` で変える。フィールドへの再代入(`st.pos = ...`)は使わない。
3. **新しい値を返す**: 診断(`Diagnostic`)やトークンは不変の値として作る。例外が無いので、失敗は値(`LexFail`)として返し、呼出し側が `case` で分ける。

困った所(隠さずに記録): 例外が無いので「深い関数から一気に抜ける」ことができない。そこで、診断を積んで位置を本文の終わりにし、各ループの条件に `errs.len() == 0` を入れた。`pop` は `Option` を返すので、捨てるときも `case` で受ける小さな関数 `drop` が要る。いずれも#33(フィールド書込み)が決まれば書き方が変わりうるが、今の構文で書けた。

## 実行コマンドと期待結果
```sh
ruby --disable-gems -Ilib bin/luma build compiler/main.lm -o /tmp/c1.lbc
printf 'x = 1\n' > /tmp/in.lm
ruby --disable-gems -Ilib bin/luma exec /tmp/c1.lbc -- tokens /tmp/in.lm           # C0 の tokens と同じ出力
ruby --disable-gems -Ilib bin/luma exec /tmp/c1.lbc -- tokens --json /tmp/in.lm    # C0 の tokens --json と同じ出力
ruby --disable-gems -Ilib -Itest test/diff_main.rb short   # tokens 系は一致。ast 系は Parser 前半(Issue #66)で一致、範囲外は「範囲外」
```
`luma run compiler/main.lm -- tokens FILE` でも同じ結果になる(`exec` は `.lbc` を取る)。

## 意図的な失敗例
| 入力 | 診断(stderr、終了コード2) |
|---|---|
| `x = 1 @ 2` | `in.lm:1:7: error[LUMA-L002]: unexpected character "@"` |
| `s = "abc`(閉じない) | `in.lm:1:5: error[LUMA-L003]: unterminated string literal`(開き引用符の位置) |
| `s = "a\q"` | `in.lm:1:7: error[LUMA-L004]: invalid escape sequence in string literal` |
| 不正なUTF-8(`x = \xFF`) | `in.lm:1:5: error[LUMA-L001]: invalid UTF-8 byte sequence` |
字句エラーのとき stdout には何も出さない(全トークンを得てから出力する)。

## 実装の制約と、次に発展させる点
- **未割当ての Unicode 文字**(例 U+0378)を含む文字列の `tokens` テキスト出力と L002 のメッセージは、C0(Ruby の `inspect`)と違う。`inspect.lm` が Unicode の表を持たないため(約700区間)。JSON は影響なし。
- L002 の Span の幅は診断の表示に出ないので、差分テストで幅だけの誤りは見えない(同値変異)。
- `tokens --json` の出力に空の配列・オブジェクトは現れないので、ADR 0075(空の書式、未決)には依存しない。`ast --json` では別に判断が要る。
- 次: Parser(#66 以降)。不変ASTを `struct`・`enum` で書く。構造体のフィールド書込み(#33)が決まれば、状態の持ち方を見直す。
- 変異テストの読み方は `docs/lessons/sh2-diff-test.md`。
