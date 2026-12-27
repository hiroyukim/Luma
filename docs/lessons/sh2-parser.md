# 教材: ASTとParserをLumaで書く(SH2、Issue #66、ADR 0083・0084)

## 解決する問題と理論用語
構文解析(parsing)は、トークン列を**抽象構文木(AST)**にする工程。C0(Ruby製)の再帰下降Parserを、Lumaの列挙型・構造体・`Result`/`try` で書き直し、`ast`・`ast --json` の出力が**バイト一致**することで、Luma でコンパイラの中核が書けることを確かめる。要点は4つ。
- **再帰下降と優先順位の水準**: 水準ごとに「1つ下の水準を読み、同じ水準の演算子が続く間、左へ畳み込む」(左結合)。`||` < `&&` < 等値 < 順序比較 < 加減 < 乗除 < 単項 < 後置 < primary(ADR 0005)。等値・順序比較だけは**非結合**(`1 < 2 < 3` は P007)。
- **NEWLINE は文区切りだが、括弧内・二項演算子の直後では継続**。Lexer は NEWLINE を残し、継続の判定は Parser が文脈で行う(`括弧の深さ` と `in_body`)。
- **ASTは不変の値**。ノードは Span(UTF-8バイト位置の半開区間)を持ち、変換は新しいノードを返す。
- **エラーは値で返す**。例外が無いので `Result[Node, Diagnostic]` と `try(expr)`(`Err` なら現在の関数から返る)で伝える。

- **後半の構文(ADR 0084)**: 定義(`struct`・`enum`・`module`・`require`・`interface`・`impl`)は、本体を「終端(`end`)まで読む」小さな再帰下降で、本体の中の改行は文区切り(括弧の継続を解除)。`case/in` は対象の式 → `in` の腕(パターンは「コンストラクタ名と、その直下の名前か `_`」まで、入れ子・リテラルは無い)→ 任意の `else` → `end`。`do` ブロックは直前の呼出しの閉じ括弧と**同じ行**にあるときだけ結びつく(改行では結びつかない)。修飾名 `Std::IO.puts(...)` は入れ子にせず、書かれたとおりの1つの名前(`::`・`.` の前後に空白は置けない)。`Name.new(...)` の `new` は予約語ではなく、`.new(` の並びのときだけ生成式。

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

後半の例:
```
enum Opt[T]
  Nothing
  Just(T)
end
```
```
Program(EnumDef(Opt, T, [VariantDecl(Nothing), VariantDecl(Just, T)]))
```
`ast --json` では `EnumDef` が `params`(型パラメータ名の配列)と `name` を持つ。`case e` の `else` の腕は `pattern` が無いので、`CaseArm(else, Block(...))` と表示し、JSON の子は本体だけ。`xs.each do |x| ... end` は `MethodCall(Var(xs), each, DoBlock([BlockParam(x)], Block(...)))`。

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
| 構造体・列挙型・モジュール・interface/impl・require の定義 | `Structs`・`Enums`・`Modules`・`Interfaces`(`parse_struct` ほか) | `parse_struct`・`parse_enum`・`parse_module`・`parse_interface`・`parse_impl`・`parse_require`(`NStructDef`・`NEnumDef`・`NModuleDef`・`NInterfaceDef`・`NImplDef`・`NRequire`) |
| `case/in` | `Enums#parse_case`・`parse_in_arm`・`parse_pattern` | `parse_case`・`parse_in_arm`・`parse_pattern`(`NCase`・`NCaseArm(Option[Node], …)`・`NPattern`・`NBinding`) |
| `defer`・`do` ブロック | `Statements#parse_defer`・`Blocks#parse_trailing_block` | `parse_defer`・`parse_trailing_block`(呼出しの `block` は `Option[Node]`) |
| 修飾名・構造体の生成 | `Modules#parse_qualified_call`・`Structs#parse_struct_new` | `parse_qualified_call`・`parse_struct_new`(`NCall` の名前は `Std::IO.puts` の文字列) |
| 「未対応」の明示 | (全部読める) | 前半は `Err` に code `C1-UNSUPPORTED`。後半(ADR 0084)で Parser は返さなくなった。`cli.lm` の仕組みは将来のために残る |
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
ruby --disable-gems -Ilib -Itest test/diff_main.rb short                          # 差分テスト(短縮版。全件一致)
```

## 意図的な失敗例
| 入力 | 診断(stderr、終了コード2) |
|---|---|
| `1 < 2 < 3` | `in.lm:1:7: error[LUMA-P007]: comparison operators do not chain; add parentheses` |
| `(1 + 2` | `in.lm:2:1: error[LUMA-P002]: expected ')' to close '(' but found end of input` |
| `def f: Int\n  1 2\nend` | `in.lm:2:5: error[LUMA-P003]: unexpected integer "2" after statement` |
| `struct P x: Int\nend` | `in.lm:1:10: error[LUMA-P005]: expected newline or ';' after the struct name but found identifier "x"` |
| `case e\nin _\n  1\nend` | `in.lm:2:4: error[LUMA-P005]: a pattern must start with a constructor name; use 'else' to match anything` |
| `Std::IO.puts` | `in.lm:1:13: error[LUMA-P005]: expected '(' after Std::IO.puts`(修飾名の呼出しは括弧が必須) |
| `xs.each do |x\n  1\nend` | `in.lm:1:14: error[LUMA-P005]: expected '|' to close the block parameters but found newline "\n"` |

## 実装の制約と、次に発展させる点
- C0 の文法は全部読める(範囲外の構文は無い)。型パラメータ境界 `[T: Iface]`(#73、ADR 0085)も読める(Issue #83、ADR 0089)。`NDef` の `bounds`(`Array[Option[Node]]`、境界なしは `None`)は C0 の `Def#bounds` に対応し、`ast` は `Def(f, T: Shape, ...)`、`--json` は境界があるときだけ `bounds: {"T": "Shape"}`、子は境界の型参照・引数・戻り型・本体の順。P008(複数の境界。`T: A, B` は境界の後の境界なしの型パラメータとして拒否)・P009(境界が型引数つき・関数型)・`enum E[T: X]` の P002 も C0 と同じ。例: `def f[T: Shape](x: T): Int`。実行: `ruby -Ilib bin/luma exec c1.lbc -- ast FILE --json`(C1 のビルドは `rake diff` 系と同じ)。意図的な失敗例: `def f[T: A + B]` は `LUMA-P008`。制約: C1 の型検査・単相化は境界を知らない(SH3)。
- 括弧の入れ子は約81段、`if` 65段、`case` 61段、`do` ブロック 54段まで(VM の呼出し深さ 1000。実測)。C0 との差は、`LUMA-R002` として見える。
- 構造体の `with`(ADR 0079)は構文が未決で、未実装。
- 差分テストは全入力(`examples/` 全件を含む)で一致し、範囲外は0。変異テスト(`rake diff:mutate`、前半17件・後半18件)で、検査が働くことを確かめた。
