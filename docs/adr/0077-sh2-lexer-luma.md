# ADR 0077: LexerのLuma実装(Issue #65、SH2、暫定)

日付: 2026-12-26 / 状態: 承認済み(2026-12-26、ユーザーが推奨どおりに決定。Unicode 制約の許容は ADR 0078)。**暫定判断**として後から覆せる。根拠: `docs/spec/self_hosting.md` 7節(SH2)・8節、Issue #65・#64、ADR 0072・0075・0076。仕様は書き換えない。

## 決めたこと
1. **ファイル**: `compiler/token.lm`(列挙型 `TokenType`、構造体 `Token`)、`lexer.lm`(`Luma::Lexer.tokenize`)、`inspect.lm`(Ruby の `String#inspect` と同じ表示)、`token_print.lm`(`tokens`・`tokens --json` の出力)。`cli.lm` は `tokens` をこれにつなぎ、`ast` は未対応のまま。
2. **変種名の接頭辞**: `TokenType` の変種は `Tk` で始める(`TkPlus`、`TkEof` ...)。変種名はプログラム全体で1つの名前空間(T005)で、`Severity`(`SevError`)・`Json`(`JNull`)と重ならないため。C0 の Symbol(`:and_and`)と1対1で、`Luma::Token.name` が C0 の `type.to_s` と同じ小文字名、`upper_name` が `upcase` を返す。
3. **状態の持ち方(#33 のフィールド書込みを使わない)**: 走査位置はローカル変数のループと「次の位置を返す関数」。C0 の `@modes`・`@open` は `LexState` の中の `Array[Int]`(`push`・`pop`・添字)。出力と診断も `LexState` 内の `Array`。構造体のフィールドは作った後に差し替えない。C0 の `raise CompileError` に当たるものは、診断を `errs` に積み、位置を本文の終わりへ進めてループを終える(最初の診断だけが有効)。`return` は使えるが、結果の型は列挙型 `LexResult`(`LexOk`・`LexFail`)で返す。**書けなかった箇所は無い**(#33 は未決のまま、触れていない)。
4. **行・列は本文の1回走査**で求める(`token_print.lm`)。トークンごとに `Luma::Source.location` を呼ぶと O(n²) になる。トークンは開始位置の昇順で、本文は Lexer を通った有効なUTF-8なので、列は復号したスカラー値の数、行は LF の数 + 1。`Luma::Source.location`(不正UTF-8も数える一般の関数)とは別経路なので、差分テストで一致を確かめる。
5. **`tokens --json` に空の配列・オブジェクトは現れない**(トークン列は EOF を必ず含み、各オブジェクトは全キーを持つ。examples 全件・字句エラー入力・空入力・境界入力で C0 の出力を JSON として読み、空が無いことをテストで検査)。したがって ADR 0075 の「空の書式の既定」は決めず、`Luma::Json.pretty` の引数には `false` を渡すが結果に効かない。**ADR 0075 は未承認のまま**。`ast --json`(#66 以降)は別に判断する。
6. **字句エラーの診断**: code は L001(不正なUTF-8)・L002(未導入の文字)・L003(未終端の文字列)・L004(不正なエスケープ)で、C0 と同じ。新しい code は足さない。メッセージの `unexpected character "…"` の部分は Ruby の `String#inspect` と同じ形(`inspect.lm`)。
7. **L002 の Span の幅は診断の表示に出ない**(表示は開始位置だけ)。差分テスト(stdout・stderr・終了コード)では幅だけの誤りを検出できない(同値変異)。幅は `fail` の第5引数で C0 と同じ値(その文字のバイト幅)にしてあり、検出できる形(診断の文字が切れる)の変異を登録した。

## 制約・未対応(成功を装わない)
- **`inspect.lm` は、未割当ての符号位置(Unicode 15.0 の Cn。Ruby 3.2.3 で約700区間)を `\uXXXX` に直さない**(表を持たない)。割当て済みの制御文字・C1(U+0080〜9F)・U+2028/2029・非文字(U+FDD0〜FDEF、各面の U+xFFFE・U+xFFFF)は C0 と同じに直す。ソースの文字列に未割当ての文字(例 U+0378)を含む入力は、`tokens`(テキスト)の lexeme と、L002 のメッセージで C0 と違う出力になる。`tokens --json` は影響を受けない(JSON は素通し)。差分テストの入力に含めていない。表を足す案は、必要になってから別 Issue で決める。
- Ruby の `inspect` を使わない理由: C1 は Ruby を呼ばない(CLAUDE.md 1節)。
- 未決(spec 10節): #33、#36、#37、保留中の値のタスク間共有には触れていない。

## 影響
- 追加: `compiler/{token,lexer,inspect,token_print}.lm`。変更: `compiler/cli.lm`(`tokens` をつなぐ。`ast` の文言は `Parser は SH2 の後続Issue(#66 以降)`)。
- テスト基盤: `test/diff_harness.rb` に `TOKEN_MODES`(tokens 系だけの比較)、`Corpus.lexer`・`Corpus.mutation`、子プロセスを並べる `parallel_map`(`JOBS = 6`)、C0 結果の `Runners.memoize`。`test/diff_lexer_inputs.rb`(境界入力と、手で決めた診断の期待値)、`test/diff_lexer_mutations.rb`(変異の登録簿)。
