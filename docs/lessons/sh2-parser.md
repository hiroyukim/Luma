# 教材: ASTとParser前半をLumaで書く(SH2、Issue #66、ADR 0083)

## 解決する問題と理論用語
構文解析(parsing)は、トークン列を**抽象構文木(AST)**にする工程。C0(Ruby製)の再帰下降Parserを、Lumaの列挙型・構造体・`Result`/`try` で書き直し、`ast`・`ast --json` の出力が**バイト一致**することで、Luma でコンパイラの中核が書けることを確かめる。要点は4つ。
- **再帰下降と優先順位の水準**: 水準ごとに「1つ下の水準を読み、同じ水準の演算子が続く間、左へ畳み込む」(左結合)。`||` < `&&` < 等値 < 順序比較 < 加減 < 乗除 < 単項 < 後置 < primary(ADR 0005)。等値・順序比較だけは**非結合**(`1 < 2 < 3` は P007)。
- **NEWLINE は文区切りだが、括弧内・二項演算子の直後では継続**。Lexer は NEWLINE を残し、継続の判定は Parser が文脈で行う(`括弧の深さ` と `in_body`)。
- **ASTは不変の値**。ノードは Span(UTF-8バイト位置の半開区間)を持ち、変換は新しいノードを返す。
- **エラーは値で返す**。例外が無いので `Result[Node, Diagnostic]` と `try(expr)`(`Err` なら現在の関数から返る)で伝える。

## 小さい入力例と変換前後
```
def f(a: Int): Int
  a + 2 * 3
end
```
```
Program(Def(f, [Param(a, Int)], Int, Block(Add(Var(a), Mul(Int(2), Int(3))))))
```
`ast --json` は `{type, span, line, column, [value], [name], children}` の木(キー順は固定、ADR 0007・0009)。`Add` の span は `a` の開始から `3` の終端まで(`join`)。括弧は木にならないが、Span は括弧を含める。

## どのクラス・メソッド・データ構造に対応するか
| 理論 | C0(Ruby) | C1(Luma) |
|---|---|---|
| ASTノード | `Struct` のクラス群(`AST::Add` ...) | `enum Node`(`NBinary(BinOp, Node, Node, Span)` ...。`compiler/ast.lm`) |
| 二項・単項の種別 | クラス(`Add`・`Neg`) | `enum BinOp`・`enum UnOp`(表示の名前は `ast_print.lm`) |
| 括弧の Span を含める | `rewrap(node, span)` | `Luma::Ast.with_span`(新しいノードを返す) |
| 位置と括弧の深さ | `@pos`・`@paren_depth` | `PState.reg: Array[Int]`(`reg[0]`・`reg[1]`。`set` で中身だけ変える) |
| トークンの種別の比較 | Symbol の `==` | `Luma::Token.code(t): Int`(列挙型は `==` で比べられない)。種別の番号の配列 `codes` を1回だけ作る |
| `peek`・`advance`・`accept?`・`expect` | `Cursor` モジュール | `peek`・`advance`・`accept`・`expect`(`parser.lm`) |
| 水準ごとの `parse_*` | `Expressions`(`parse_binary`・`parse_non_associative`) | `parse_level(st, level)`(水準の番号で1つにまとめた。再帰の深さの節約) |
| `in_body { … }` | ブロックで深さを保存・0・復元 | `parse_body_isolated` など(深さを保存して 0 にし、読んで戻す) |
| 構文エラー | `raise CompileError` | `Err(Diagnostic)` と `try(expr)` |
| 範囲外の構文 | (全部読める) | `Err` に code `C1-UNSUPPORTED` を入れ、`cli.lm` が「未対応」と明示して終了コード2 |
| `ast` の出力 | `ast.to_s`・`ASTPrinter` + `JsonWriter` | `ast_print.lm`(`to_text`・`to_json_value`)+ `Luma::Json` |

## Luma での状態の持ち方(Ruby版との比較)
Ruby版は `@pos += 1` と例外で書く。Luma では(Lexer と同じ方式で)次の形で書いた。
1. **Array を状態の入れ物にする**: `PState` のフィールドは差し替えない。位置は `st.reg.set(0, p)` で中身だけ変える。構造体のフィールドへの書込み(#33、未決)は使っていない。
2. **`try` で伝える**: 深い所の失敗を、`Result` を返す関数の連鎖で外へ運ぶ。`x = try(parse_x(st))`。`Err` の後は何も読まない。
3. **新しい値を返す**: ノードは作ったら変えない。`left = NBinary(op, left, right, …)` は、新しいノードで `left` を置き換える。

困った所(隠さずに記録):
- **列挙型どうしは `==` で比べられない**ので、種別の番号(`Token.code`)にした。比べるたびに `code(want)` の `case` を通る。
- **VM の呼出し深さは 1000**。水準ごとに関数を分けると括弧1段で約19呼出しになり、約50段で `LUMA-R002`。1つの `parse_level` にまとめて約85段にした(C0 はもっと深く読める。**差が残る**)。
- 文字列の等値も `==` ではなく `Std::Bytes.equals`(`struct_new_ahead` の `new` の判定)。

## 実行コマンドと期待結果
```sh
ruby --disable-gems -Ilib bin/luma build compiler/main.lm -o /tmp/c1.lbc
printf 'def f(a: Int): Int\n  a + 2 * 3\nend\n' > /tmp/in.lm
ruby --disable-gems -Ilib bin/luma exec /tmp/c1.lbc -- ast /tmp/in.lm            # C0 の ast と同じ出力
ruby --disable-gems -Ilib bin/luma exec /tmp/c1.lbc -- ast --json /tmp/in.lm     # C0 の ast --json と同じ出力
ruby --disable-gems -Ilib -Itest test/diff_main.rb short                          # 差分テスト(短縮版。範囲外は「範囲外」と数える)
```

## 意図的な失敗例
| 入力 | 診断(stderr、終了コード2) |
|---|---|
| `1 < 2 < 3` | `in.lm:1:7: error[LUMA-P007]: comparison operators do not chain; add parentheses` |
| `(1 + 2` | `in.lm:2:1: error[LUMA-P002]: expected ')' to close '(' but found end of input` |
| `def f: Int\n  1 2\nend` | `in.lm:2:5: error[LUMA-P003]: unexpected integer "2" after statement` |
| `struct P\n  x: Int\nend` | `luma: ast は C1 では未対応です(…)`(stdout は空、終了コード2。次の Issue) |

## 実装の制約と、次に発展させる点
- 範囲外(次の Issue): `struct`/`enum`/`module`/`require`/`interface`/`impl`、`case/in`、`defer`、`do` ブロック、`A::b`、`Name.new(...)`。
- 括弧の入れ子は約85段まで(VM の呼出し深さ)。C0 との差は、`LUMA-R002` として見える。
- 構造体の `with`(ADR 0079)は構文が未決で、未実装。
- 差分テストは範囲内の入力で全件一致。範囲外の入力は「範囲外」として数え、合格を妨げない(範囲内の入力に未対応が出れば不合格)。変異テスト(`rake diff:mutate`、18件)で、検査が働くことを確かめた。
