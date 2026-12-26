# ADR 0083: Parser 前半のLuma実装と、差分テストの「範囲外」(Issue #66、SH2、暫定)

日付: 2026-12-26 / 状態: 承認済み(2026-12-26、luma-cycleが自動承認。ユーザー委任)。根拠: `docs/spec/self_hosting.md` 7節(SH2)・8節、Issue #66、ADR 0007・0009(`ast --json`)、ADR 0072・0075・0076・0077・0078・0079。仕様は書き換えない。

## 決めたこと
1. **範囲(縦の1単位)**: 式(優先順位・結合・単項・短絡・括弧・Unit・if 式)、文(代入・宣言・return・while)、`def`(型パラメータつき)、型注釈(型引数・関数型)、配列リテラル・添字、呼出し・型適用 `f[Int](x)`、メソッド呼出し `x.f(a)`・フィールド参照 `x.f`、文字列(補間・エスケープ)、`try(expr)`、トップレベルは「def の列」か「単一の式」。**範囲外(次の Issue)**: `struct`/`enum`/`module`/`require`/`interface`/`impl` の定義、`case/in`、`defer`、`do` ブロック(`xs.each do`・`f(x) do`)、修飾名 `A::b`、構造体の生成 `Name.new(...)`。これらに出会うと、`ast`・`ast --json` は **stderr に1行「luma: ast は C1 では未対応です(…)」を出し、stdout は空、終了コード2**(成功を装わない)。残りは Issue #66 のコメントに記録する(#66 はクローズしない)。
2. **ファイル**: `compiler/ast.lm`(列挙型 `Node`・`BinOp`・`UnOp`、`Luma::Ast`)、`parser.lm`(`Luma::Parser.parse`)、`ast_print.lm`(`ast`・`ast --json` の出力)。`cli.lm` の `ast` をこれにつなぐ。`token.lm` に `Luma::Token.code`(種別の番号)を足した(追加のみ)。
3. **AST の形**: 不変の列挙型 `Node`(変種名は `N` で始める。どの変種も最後の値が `Span`)。C0 の二項演算14個・単項2個は `NBinary(BinOp, …)`・`NUnary(UnOp, …)` にまとめ、表示の名前(`Add`・`Neg`)は `ast_print.lm` で戻す(`ast`・`ast --json` の `type` は C0 と同じ)。**ノードIDは付けない**(C0 の AST も付けない。IDは HIR・MIR の `SymbolId` 等で、SH3 以降)。変換は新しいノードを返す(括弧の Span を含める `with_span` が新しいノードを返す)。`Call`・`MethodCall` は `do` ブロックを持たない(範囲外)。
4. **状態の持ち方(#33 のフィールド書込みを使わない。ADR 0077 の Lexer の方式)**: 位置と括弧の深さは `PState` の `reg: Array[Int]`(`reg[0]`・`reg[1]`)に置き、`set` で中身だけを変える(C0 の `@pos`・`@paren_depth`)。構造体のフィールドは作った後に差し替えない。**書けなかった箇所は無い**。C0 の `in_body { … }` は、深さを保存して 0 にし、読んだ後に戻す小さな関数(`parse_body_isolated` など)で書いた。
5. **エラー伝播は `Result[…, Diagnostic]` と `try(expr)`**(受け入れ条件)。C0 の `raise CompileError` に当たる。診断の code・文言・位置は C0 と同じ(P001〜P007。新しい code は足さない)。読む順序も C0 と同じなので、範囲外の構文より前に C0 が構文エラーにする入力は、同じ診断になる。
6. **範囲外の内部の目印**: Parser は範囲外の構文で、診断 code `C1-UNSUPPORTED` を持つ `Diagnostic` を `Err` で返す。これは**利用者に表示しない内部の目印**(`cli.lm` が「未対応」の表示に変える)で、`LUMA-` の診断 code ではない(重複しない)。
7. **列挙型は `==` で比べられない**(T001)ので、トークンの種別は `Luma::Token.code(t): Int`(宣言順の番号)で比べる。Parser は種別の番号の配列 `codes` を1回だけ作り、`peek_code` で読む。
8. **再帰の深さ(既知の制約)**: Luma の VM は呼出し深さを 1000 に制限する(`LUMA-R002`)。左結合と非結合を1つの関数 `parse_level` にまとめ、括弧の入れ子1段あたりの呼出しを減らしたが、**括弧の入れ子は約85段まで**(C0 は Ruby のスタックの範囲で、もっと深い)。超えると誤った出力ではなく trap(終了コード非0)になる。テストで固定した。式の木が約900段を超える出力(`to_text` の再帰)も同じ。
9. **差分テスト基盤の変更**(受け入れ条件): `TOKEN_MODES` を廃止し、`MODES`(`tokens`・`tokens --json`・`ast`・`ast --json` の4形態)に戻した。`Input` に `scope`(`:in`・`:out`)を足した。`:out` は範囲外の構文を含む入力(`Corpus.scope_of`: 文字列・コメントを除いた本文に `struct`・`enum`・`module`・`require`・`interface`・`impl`・`case`・`defer`・`do`・`::`・`.new(` がある)。C1 が「未対応」と表示し、stdout が空で終了コードが非0なら、結果は「範囲外」(不一致でも未対応でもない。合格を妨げない)。範囲内の入力に「未対応」が出れば従来どおり「未対応」(不合格)。「未対応」と言いながら成功を装えば不一致。`Report#ok?` は、全件が「一致」か「範囲外」で、一致が1件以上のとき。Parser の境界入力(`diff_parser_inputs.rb`)は範囲内と宣言する(キーワードを含む構文エラー入力があるため)。ラベルが寛容にずれるのは範囲外の方向だけ(判定漏れは「範囲外」を許してしまうが、一致していれば「一致」)。
10. **変異テスト**: `Mutation#suite`(`:lexer`・`:parser`)。Lexer の変異は4形態、**Parser の変異は `ast` 系の2形態**(`AST_MODES`)で比べる(Parser の変異は `tokens` の出力に出ない。時間も半分)。登録は `test/diff_parser_mutations.rb` の18件。

## 未決・制約(推測しない)
- 範囲外の構文(上記1)は次の Issue。`ast` の全 examples が通るのは、その後(今の範囲内の examples は arithmetic・functions・strings・arrays・mir・mir_array・mir_string・opt・egraph・egraph_compare)。
- 構造体の `with`(ADR 0079)は構文の細部が未決なので実装しない。型パラメータ制約・既定メソッド・継承(#36・#37)に依存した書き方はしない。self_hosting.md 10節の未決(値のタスク間共有等)には触れない。
- 文字列リテラルの `Str` の表示は `inspect.lm`(ADR 0077 の制約: 未割当ての Unicode 文字の `\u` 表示は C0 と違う。差分テストの入力に含めていない)。
- 性能: 実測は `docs/selfhost/status.md`・教材に記す(根拠のない上限値を決めない)。

## 影響
- 追加: `compiler/{ast,parser,ast_print}.lm`、`test/diff_parser_{inputs,mutations}.rb`、`test/integration/sh2_parser_{expectations,corpus,mutation}_test.rb`。変更: `compiler/{cli,token}.lm`、`test/diff_harness.rb`・`diff_main.rb`、`sh2_lexer_*`・`diff_short_cli_test`・`diff_harness_test`(「Parser 未移植」の前提を新しい状態に更新。検査は弱めていない)、README・status・教材。
