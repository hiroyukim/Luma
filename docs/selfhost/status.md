# セルフホストの進み具合(C0の機能ごと)

根拠: `docs/spec/self_hosting.md` 4節・7節、ADR 0065・0068。更新日: 2026-12-27(SH2 完了判定、Issue #67、ADR 0086)。
「移植済み」は、Luma製コンパイラ(C1)で同じ機能が動き、C0と観察結果が一致した(8節の差分テスト)ことを指す。今は Lexer(未割当て文字の制約つき)・Parser/AST(型パラメータ境界 `[T: Iface]` を含む。Issue #83)・診断・Span(下表)。

## C0 のモジュール

| 機能(C0のモジュール) | 状態 | 理由・メモ |
|---|---|---|
| Lexer(`lib/luma/lexer*`、`token.rb`) | 移植済み(2026-12-26、Issue #65、ADR 0077、暫定。ただし下の制約あり) | `compiler/{token,lexer,inspect,token_print}.lm`。`tokens`・`tokens --json` が、`examples/` 全件・字句エラー入力(L001〜L004)・生成入力・境界入力(空、末尾改行なし、CRLF、絵文字、不正UTF-8、未終端、巨大整数 ほか)でC0とバイト一致(stdout・stderr・終了コード、差分テストあり)。状態はフィールド書込み(#33)を使わない。**制約: 未割当ての符号位置(Unicode 15.0 の Cn)を含む文字列の `tokens` テキスト出力と L002 のメッセージは、C0(Ruby の `inspect`)と違う**(`inspect.lm` が表を持たない。JSON は影響なし)。`ast` は Parser(下の行) |
| Parser / AST(`parser*`、`ast*`) | 移植済み(2026-12-27、Issue #66・#67、ADR 0083・0084・0086、暫定。ただし下の制約あり。境界つき型パラメータ `[T: Iface]` を含む C0 の文法の全体) | `compiler/{ast,parser,ast_print}.lm`(境界は `NDef` の `bounds`: `Array[Option[Node]]`、C0 の `Def#bounds` と同じ形)。C0 の文法の全体(式・文・`def`・`if`/`while`・型注釈・配列・呼出し・型適用・メソッド・フィールド・`try`・文字列補間と、`struct`・`enum`・`module`・`require`・`interface`・`impl` の定義、`case/in`、`defer`、`do` ブロック、`A::b`、`Name.new(...)`)の `ast`・`ast --json` が、`examples/` 全件、構文エラー入力(P001〜P007)・生成入力・UTF-8・CRLF・境界入力(233件)でC0とバイト一致(差分テストあり、Parser への変異44件を全件検出)。不変の列挙型 `Node`、状態はフィールド書込み(#33)を使わず、エラーは `Result` と `try`。**制約**: (1) 括弧の入れ子は約81段、`if` 65段、`case` 61段、`do` ブロック 54段まで(VM の呼出し深さ 1000。超えると `LUMA-R002`。C0はもっと深い)。(2) 型パラメータ境界 `[T: Iface]`(#73、ADR 0085)は、Issue #83(ADR 0089)で C1 の Parser・AST・`ast` に移植し、境界つきの入力(`[T: Iface]`・`[R: Reader, W: Writer]`・境界なしが先の混在・複数行・重複名)の `ast`・`ast --json` と、P008・P009・P005・`enum E[T: X]` の P002 が C0 とバイト一致(差分テストあり。以前の既知の差は解消)。C1 の型検査・単相化の境界は未移植(SH3、#79)。(3) 構造体の `with`(ADR 0079)は C0 の文法にも無い |
| 診断(`diagnostic`) | 移植済み(2026-12-27、Issue #62・#65・#66・#67、ADR 0072・0086) | `compiler/diagnostic.lm`。`format`、Lexer の診断(L001〜L004)、Parser の診断(P001〜P007)の code・位置・文言・終了コードが C0 と一致(差分テストあり)。終了コードは `compiler/main.lm` が `host_exit` で返す(Issue #71)。読込み失敗の文言も一致(Issue #70、ADR 0073 決定2)。Parser の診断 P008・P009(境界 `[T: Iface]`、ADR 0085)も、code・位置・文言・終了コードが C0 と一致(Issue #83、ADR 0089) |
| Span(`span`、`source`) | 移植済み(2026-12-27、Issue #62・#65・#67、ADR 0072) | `compiler/{span,source}.lm`。UTF-8 バイト位置の半開区間と、行・列(Unicode スカラー値単位、1始まり)の計算(UTF-8多バイト・CRLF・不正なUTF-8含む)が C0 と一致(差分テストあり)。`ast --json` の `span`・`line`・`column` も一致 |
| Resolver(`resolver*`) | 未移植 | SH3 の対象。`Map` は用意済み(ADR 0061)。MIR対応が未実装(H001) |
| Loader(`loader`) | 未移植 | SH3 の対象。`File` 型(SH1)が前提 |
| TypeChecker(`type_checker`、`typecheck/`) | 未移植 | SH3 の対象。サブセットで先行する |
| Compiler(`compiler*`、AST→バイトコード) | 未移植 | SH3 の対象。既定経路(AST→バイトコード)に合わせる |
| Verifier(`bytecode/verifier*`) | 未移植 | SH3 の対象 |
| Serializer(`bytecode/serializer*`、`.lbc` 書出し) | 未移植 | SH3 の対象。決定的な出力(3節)はC0で導入済み(ADR 0068) |
| HIR / MIR / SSA / 最適化 / e-graph(`hir*`、`mir*`) | 未移植 | SH4 の対象(採用分) |
| Evaluator(参照評価器) | 未移植(Ruby製のまま) | 基準実装として残す。C1の対象かはSH4で決める |
| VM(`vm*`) | 未移植(Ruby製のまま) | spec 1節: Luma製VMは範囲外 |
| Heap / GC(`heap*`) | 未移植(Ruby製のまま) | spec 1節: 実行基盤はRuby |
| Host(`host/`、Host ABI) | 未移植(Ruby製のまま) | spec 1節。fd 操作・`host_args` は実装済み(ADR 0066・0067)。`host_exit(code)` も実装済み(Issue #69、ADR 0073・0074、暫定。C1 の入口は #71 で切替済み) |
| 差分テスト基盤(C0/C1) | 用意(Issue #64、ADR 0076) | `test/diff_harness.rb`、`rake diff:short|full|mutate`。`tokens`・`tokens --json`・`ast`・`ast --json` の4形態。Lexer・Parser は全入力で一致。「範囲外」(C1が未対応と明示して非0)の仕組みは残してあるが、今は該当する構文が無く0件(ADR 0083・0084)。変異の登録簿は Lexer の12件(Issue #65)と Parser の44件(前半17・後半27、Issue #66)で、全件検出(`rake diff:mutate`)。`TOKEN_MODES` は廃止し、4形態の `MODES` に戻した。Parser の変異は `ast` 系2形態(`AST_MODES`)で比べる。後半の変異は後半の入力だけで比べる(時間を抑える) |
| JSON整形(`JSON.pretty_generate` の使用箇所、`cli.rb`・`ast_printer.rb`) | 部分的に移植(2026-12-26、Issue #63、ADR 0075、暫定) | `compiler/json.lm`(コンパイラ内部用の書出しのみ。パーサ・Std::JSON は範囲外)。C0の出力とバイト一致(差分テストあり)。空の配列・オブジェクトの書式は `[]`・`{}` に固定(Issue #72、ADR 0078 決定1)。C0 の `tokens --json`・`ast --json` は自前整形 `Luma::JsonWriter`(`lib/luma/json_writer.rb`。json gem に依存せず、`--disable-gems`(json 2.6.3)と `bundle exec`(3.3.2)で同じバイト列)。C1 の `Luma::Json.pretty(v)` の既定は `[]`・`{}`、旧形式は `pretty_with(v, false)` の比較用のみ。`tokens --json` は Issue #65、`ast --json` は Issue #66 でこれを使う |
| CLI(`cli*`) | 入口のみ(Issue #62) | `compiler/{main,cli}.lm` が `tokens` と `ast`(`<file> [--json]`)の引数処理とソース読込み。`tokens` は Lexer(Issue #65)、`ast` は Parser(Issue #66 の前半・後半)で実装済み。他のサブコマンドは未移植 |

## SH2 完了(Issue #67、ADR 0086)

- **完了した範囲(サブセットではなく C0 の文法の全体)**: Lexer・Parser・AST・診断・Span。`tokens`・`tokens --json`・`ast`・`ast --json`・診断・終了コードが、`examples/` 全件、`test/` の `.lm` 全件、`stdlib/`・`bench/` の `.lm`、構文エラー入力、生成入力、境界入力で C0 とバイト一致する。`compiler/*.lm`(C1 自身)の `ast`・`ast --json` も完全版(`rake diff:full`)で一致する。変異テスト(Lexer 12件・Parser 44件)は全件検出。`--disable-gems` で動き、C1 の `ast` は Ruby 製の Lexer・Parser・AST を読み込まない。
- **サブセットと全機能の区別**: SH2 が終わっても、C1 は `tokens`・`ast` しかできない。Resolver・Loader・TypeChecker・Compiler・Verifier・Serializer(SH3)、HIR/MIR/SSA/最適化(SH4)は未移植で、**全機能の自己コンパイルではない**。C0→C1→C2→C3 の固定点は SH3 以降。
- **残る差(隠さない)**: (1) 型パラメータ境界 `[T: Iface]` の構文は C1 の Parser も受理して C0 と一致する(Issue #83。以前の既知の差は解消)。C1 の型検査・単相化の境界は SH3(#79)で未移植。(2) 入れ子の深さは C1 が浅く(括弧 約81段・`if` 65段・`case` 61段・`do` 54段)、超えると `LUMA-R002`。(3) 未割当て符号位置(Cn)を含む文字列の `tokens` テキスト出力。(4) 構造体の `with` は C0 の文法にも無い。
- 計測した実行時間は教材 `docs/lessons/sh2-completion.md`。

## 段階ごとの前提

- SH0(この段階): 決定的な `.lbc`、`exec` がコンパイラ部品を読み込まない検査、`bootstrap/`・`compiler/`・この表。
- SH1: `File` 型・バッファ・`read_line`・`read_text` の置換・`puts` の fd 1 化・札方式の廃止は実装済み(ADR 0069〜0071、暫定)。`copy`・`BufReader[R]` は #36 の後。
- SH2〜SH4: 上の表の「未移植」を、段階ごとに「移植済み」へ更新する。
