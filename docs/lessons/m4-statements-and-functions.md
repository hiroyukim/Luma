# M4: 文・関数・if/whileの構文

## 解く問題
式1つだけの言語を、代入・分岐・反復・関数定義を持つ言語へ広げる。ここでは構文(Lexer/Parser/AST)だけを作る。型検査と実行は #12・#13 で、`luma run` はまだ使えない。

## 小さい入力と変換
`examples/functions.lm`(設計書3.3)。

```sh
ruby --disable-gems -Ilib bin/luma tokens examples/functions.lm
ruby --disable-gems -Ilib bin/luma ast examples/functions.lm
ruby --disable-gems -Ilib bin/luma ast --json examples/functions.lm
```

`ast` の出力(整形):
```
Program(
  Def(square, [Param(x, Int)], Int, Block(Mul(Var(x), Var(x)))),
  Def(main, [], Int, Block(
    Assign(a, Call(square, Int(3))),
    Assign(total, Int(0)),
    While(Lt(Var(total), Var(a)), Block(Assign(total, Add(Var(total), Int(1))))),
    Var(total))))
```

## 理論用語と実装の対応
- 文と式: `Block` は文の並びで、最後の式が値になる(末尾式の戻り値)。`if` は式で、`while`・代入・`return` は文。→ `Parser::Statements`、`Parser::Primaries#parse_if`。
- 優先順位: `||` < `&&` < 等値 < 順序比較 < 加減 < 乗除 < 単項。比較は非結合で `a < b < c` は `LUMA-P007`。→ `Parser::Expressions`。
- 予約語: `def if elsif else while end return true false` は識別子に使えない。`true = 1` は構文エラー。→ `Lexer::KEYWORDS`。
- 呼出しと参照: `f(1)` は呼出し(括弧必須)、`f` だけならローカル参照 `Var`。→ `Parser::Primaries#parse_name`。
- `elsif` は入れ子の `if ... else` の糖衣。ASTでは `If(a, Block(..), Block(If(b, ...)))` になる。
- 宣言と代入: `count: Int = 0` は `Declare`、`count = 0` は `Assign`。型や再宣言の検査はまだしない。

## 改行規則
- 二項演算子・`=`・`,` の直後の改行は継続。`(`/`)` の内側も継続。
- `a\n+ b` は2文(行頭の演算子は前の行へ継続しない)。
- 本体は `end`/`else`/`elsif`/EOF で終わる。`end` の前に `;` は不要。
- `return` の直後が改行・`;`・`end` なら値なし(Unit)。

## 失敗例
| 入力 | 結果 |
|---|---|
| `def f: Int⏎ 1⏎`(`end` 無し) | `LUMA-P004`(EOFの位置) |
| `def f(x): Int` | `LUMA-P005`(引数の型が無い) |
| `x: Int` | `LUMA-P005`(初期値が必須) |
| `a < b < c` | `LUMA-P007`(2つ目の `<`) |
| `a ! b` | `LUMA-L002`(`!` は未導入) |
| `luma run examples/functions.lm` | 未対応と表示して終了コード2 |

## 制約と次の段階
- トップレベルは `def` の列、または単一の式(ADR 0009、暫定)。
- 関数名末尾の `?`/`!`、文字列・配列・構造体、`module`/`require`、`do` ブロックは未対応。
- 次: #12 の型検査(未定義名、未初期化、再代入の型変更、Bool以外の条件、戻り型)と #13 の実行。
