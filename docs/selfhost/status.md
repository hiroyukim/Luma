# セルフホストの進み具合(C0の機能ごと)

根拠: `docs/spec/self_hosting.md` 4節・7節、ADR 0065・0068。更新日: 2026-12-27(SH2 完了判定、Issue #67、ADR 0086。SH3 の最初の縦スライス、Issue #75、ADR 0088。SH3 の第2の縦スライス: 文字列・Bytes・配列・Map、Issue #76、ADR 0093〜0095)。
「移植済み」は、Luma製コンパイラ(C1)で同じ機能が動き、C0と観察結果が一致した(8節の差分テスト)ことを指す。今は Lexer(未割当て文字の制約つき)・Parser/AST(型パラメータ境界 `[T: Iface]` を含む。Issue #83)・診断・Span(下表)と、SH3 の縦スライス(Int/Bool/Unit に、文字列・Bytes・配列・Map を足した `build`。Resolver・TypeChecker・Compiler・Serializer の一部。下表と「SH3 の最初の縦スライス」「SH3 の第2の縦スライス」)。

## C0 のモジュール

| 機能(C0のモジュール) | 状態 | 理由・メモ |
|---|---|---|
| Lexer(`lib/luma/lexer*`、`token.rb`) | 移植済み(2026-12-26、Issue #65、ADR 0077、暫定。ただし下の制約あり) | `compiler/{token,lexer,inspect,token_print}.lm`。`tokens`・`tokens --json` が、`examples/` 全件・字句エラー入力(L001〜L004)・生成入力・境界入力(空、末尾改行なし、CRLF、絵文字、不正UTF-8、未終端、巨大整数 ほか)でC0とバイト一致(stdout・stderr・終了コード、差分テストあり)。状態はフィールド書込み(#33)を使わない。**制約: 未割当ての符号位置(Unicode 15.0 の Cn)を含む文字列の `tokens` テキスト出力と L002 のメッセージは、C0(Ruby の `inspect`)と違う**(`inspect.lm` が表を持たない。JSON は影響なし)。`ast` は Parser(下の行) |
| Parser / AST(`parser*`、`ast*`) | 移植済み(2026-12-27、Issue #66・#67、ADR 0083・0084・0086、暫定。ただし下の制約あり。境界つき型パラメータ `[T: Iface]` を含む C0 の文法の全体) | `compiler/{ast,parser,ast_print}.lm`(境界は `NDef` の `bounds`: `Array[Option[Node]]`、C0 の `Def#bounds` と同じ形)。C0 の文法の全体(式・文・`def`・`if`/`while`・型注釈・配列・呼出し・型適用・メソッド・フィールド・`try`・文字列補間と、`struct`・`enum`・`module`・`require`・`interface`・`impl` の定義、`case/in`、`defer`、`do` ブロック、`A::b`、`Name.new(...)`)の `ast`・`ast --json` が、`examples/` 全件、構文エラー入力(P001〜P007)・生成入力・UTF-8・CRLF・境界入力(233件)でC0とバイト一致(差分テストあり、Parser への変異44件を全件検出)。不変の列挙型 `Node`、状態はフィールド書込み(#33)を使わず、エラーは `Result` と `try`。**制約**: (1) 括弧の入れ子は約81段、`if` 65段、`case` 61段、`do` ブロック 54段まで(VM の呼出し深さ 1000。超えると `LUMA-R002`。C0はもっと深い)。(2) 型パラメータ境界 `[T: Iface]`(#73、ADR 0085)は、Issue #83(ADR 0089)で C1 の Parser・AST・`ast` に移植し、境界つきの入力(`[T: Iface]`・`[R: Reader, W: Writer]`・境界なしが先の混在・複数行・重複名)の `ast`・`ast --json` と、P008・P009・P005・`enum E[T: X]` の P002 が C0 とバイト一致(差分テストあり。以前の既知の差は解消)。C1 の型検査・単相化の境界は未移植(SH3、#79)。(3) 構造体の `with`(ADR 0079)は C0 の文法にも無い |
| 診断(`diagnostic`) | 移植済み(2026-12-27、Issue #62・#65・#66・#67、ADR 0072・0086) | `compiler/diagnostic.lm`。`format`、Lexer の診断(L001〜L004)、Parser の診断(P001〜P007)の code・位置・文言・終了コードが C0 と一致(差分テストあり)。終了コードは `compiler/main.lm` が `host_exit` で返す(Issue #71)。読込み失敗の文言も一致(Issue #70、ADR 0073 決定2)。Parser の診断 P008・P009(境界 `[T: Iface]`、ADR 0085)も、code・位置・文言・終了コードが C0 と一致(Issue #83、ADR 0089) |
| Span(`span`、`source`) | 移植済み(2026-12-27、Issue #62・#65・#67、ADR 0072) | `compiler/{span,source}.lm`。UTF-8 バイト位置の半開区間と、行・列(Unicode スカラー値単位、1始まり)の計算(UTF-8多バイト・CRLF・不正なUTF-8含む)が C0 と一致(差分テストあり)。`ast --json` の `span`・`line`・`column` も一致 |
| Resolver(`resolver*`) | 部分的に移植(2026-12-27、Issue #75・#76、ADR 0088・0093、暫定。**名前の表と、修飾名の呼出しの `LUMA-T046` だけ**(補間・配列・添字・メソッドの中も探す)。モジュールの平坦化・prelude の短縮形は未移植) | `compiler/{symbols,resolver}.lm`。差分テストで診断が C0 と一致(`t046_*`、#76 で補間・配列・添字・メソッドの中の5件を追加)。モジュール・`require` を含む入力は「未対応」(それ以外は未移植)。`Map` は用意済み(ADR 0061) |
| Loader(`loader`) | 未移植 | SH3 の対象。`File` 型(SH1)が前提 |
| TypeChecker(`type_checker`、`typecheck/`) | 部分的に移植(2026-12-27、Issue #75・#76、ADR 0088・0093、暫定。**Int・Bool・Unit・String・Bytes・`Array[T]`・`Map[K, V]`・`Never` と、メソッド・組込みの結果の `Option[T]` の範囲だけ**。それ以外は未移植) | `compiler/{ty,typed,typecheck,symbols,subset}.lm`。式・文・`def`・`main`(`LUMA-T001`〜`T009`・`T012`)に加え、配列・Map・補間・組込み関数の診断(`T001`・`T002`・`T009`・`T022`・`T024`・`T025`・`T044`・`T069`)の code・位置・文言・順序が C0 と一致(差分テスト。診断入力 #75 の42件と #76 の62件、変異あり)。型付きの木(`Typed`)を作る(ADR 0093 決定1)。`Option[T]` の単相化の順序と上限128も C0 と同じ。構造体・列挙型・型注釈の `Option`/`Result`・ジェネリクス・`case`・`try`・`defer`・`do`・インターフェース・Host の組込み関数は**未移植**(「未対応」と表示して非0) |
| Compiler(`compiler*`、AST→バイトコード) | 部分的に移植(2026-12-27、Issue #75・#76、ADR 0088・0093・0094、暫定。**Int・Bool・Unit・String・Bytes・配列・Map の命令だけ**。それ以外は未移植) | `compiler/{bytecode,codegen}.lm`。命令列・オペランド・Span・定数表(文字列を含む)・関数表・配列型表・Map型表・列挙型表(`Option[T]`)・ローカル slot が C0 とバイト一致(`examples/` のうち範囲内の10件と `bench/` の2件、生成を含む入力 #75 の39件と #76 の52件)。範囲外の添字などの trap は VM の命令が行い、`exec` の結果が C0 と一致。既定経路(AST→バイトコード、ADR 0081)。構造体・列挙型・`case`・`try`・`defer`・`do`・ジェネリクス・Host の組込みなどの命令は**未移植** |
| Verifier(`bytecode/verifier*`) | 未移植 | SH3 の対象 |
| Serializer(`bytecode/serializer*`、`.lbc` 書出し) | 部分的に移植(2026-12-27、Issue #75・#76、ADR 0088・0091・0094、暫定。書出しだけ。**読込み(`decode`)は C0 の `exec` の仕事で未移植**) | `compiler/lbc.lm`(整形は `json.lm`)。`.lbc` がC0とバイト一致(キーの順序・末尾の改行・ソースの識別は basename・文字列定数・配列型表・列挙型表・Map型表は使うときだけ `block_types` の後)。C0 の書出しは `Luma::JsonWriter` に替えた(空の配列は `[]`。json gem の版に依存しない。ADR 0091)。構造体表・ブロック型表は常に空 |
| HIR / MIR / SSA / 最適化 / e-graph(`hir*`、`mir*`) | 未移植 | SH4 の対象(採用分) |
| Evaluator(参照評価器) | 未移植(Ruby製のまま) | 基準実装として残す。C1の対象かはSH4で決める |
| VM(`vm*`) | 未移植(Ruby製のまま) | spec 1節: Luma製VMは範囲外 |
| Heap / GC(`heap*`) | 未移植(Ruby製のまま) | spec 1節: 実行基盤はRuby |
| Host(`host/`、Host ABI) | 未移植(Ruby製のまま) | spec 1節。fd 操作・`host_args` は実装済み(ADR 0066・0067)。`host_exit(code)` も実装済み(Issue #69、ADR 0073・0074、暫定。C1 の入口は #71 で切替済み) |
| 差分テスト基盤(C0/C1) | 用意(Issue #64、ADR 0076) | `test/diff_harness.rb`、`rake diff:short|full|mutate`。`tokens`・`tokens --json`・`ast`・`ast --json` の4形態と、`build`(Issue #75。`test/sh3_helpers.rb` の実行器を `DiffHarness.compare` に渡す。`.lbc` のバイト列・診断・終了コード。入力 `test/diff_sh3_inputs.rb`、変異39件 `test/diff_sh3_mutations.rb`。Issue #76 の入力 `test/diff_sh3_collections_inputs.rb`(範囲内52件・診断62件・範囲外13件)、変異65件 `test/diff_sh3_collections_mutations.rb`。基盤 `test/diff_harness.rb` は変えていない)。Lexer・Parser は全入力で一致。「範囲外」(C1が未対応と明示して非0)の仕組みは残してあるが、今は該当する構文が無く0件(ADR 0083・0084)。変異の登録簿は Lexer の12件(Issue #65)と Parser の44件(前半17・後半27、Issue #66)で、全件検出(`rake diff:mutate`)。`TOKEN_MODES` は廃止し、4形態の `MODES` に戻した。Parser の変異は `ast` 系2形態(`AST_MODES`)で比べる。後半の変異は後半の入力だけで比べる(時間を抑える) 所要時間の短縮(並列度・変異の手がかり・テストファイルの別プロセス分割。Issue #84、ADR 0090、[docs/test-time.md](../test-time.md))は、比べる内容を変えない。 |
| JSON整形(`JSON.pretty_generate` の使用箇所、`cli.rb`・`ast_printer.rb`) | 部分的に移植(2026-12-26、Issue #63、ADR 0075、暫定) | `compiler/json.lm`(コンパイラ内部用の書出しのみ。パーサ・Std::JSON は範囲外)。C0の出力とバイト一致(差分テストあり)。空の配列・オブジェクトの書式は `[]`・`{}` に固定(Issue #72、ADR 0078 決定1)。C0 の `tokens --json`・`ast --json` は自前整形 `Luma::JsonWriter`(`lib/luma/json_writer.rb`。json gem に依存せず、`--disable-gems`(json 2.6.3)と `bundle exec`(3.3.2)で同じバイト列)。C1 の `Luma::Json.pretty(v)` の既定は `[]`・`{}`、旧形式は `pretty_with(v, false)` の比較用のみ。`tokens --json` は Issue #65、`ast --json` は Issue #66 でこれを使う |
| CLI(`cli*`) | 部分的に移植(Issue #62・#75) | `compiler/{main,cli,build}.lm` が `tokens`・`ast`(Issue #62・#65・#66)と、`build <file> -o <out.lbc>`(Issue #75、ADR 0092。Int/Bool/Unit の範囲。範囲外は「未対応」)の引数処理・ソース読込み・書出し。`run`・`exec`・`disasm`・`hir`・`ir` は未移植 |

## SH2 完了(Issue #67、ADR 0086)

- **完了した範囲(サブセットではなく C0 の文法の全体)**: Lexer・Parser・AST・診断・Span。`tokens`・`tokens --json`・`ast`・`ast --json`・診断・終了コードが、`examples/` 全件、`test/` の `.lm` 全件、`stdlib/`・`bench/` の `.lm`、構文エラー入力、生成入力、境界入力で C0 とバイト一致する。`compiler/*.lm`(C1 自身)の `ast`・`ast --json` も完全版(`rake diff:full`)で一致する。変異テスト(Lexer 12件・Parser 44件)は全件検出。`--disable-gems` で動き、C1 の `ast` は Ruby 製の Lexer・Parser・AST を読み込まない。
- **サブセットと全機能の区別**: SH2 が終わっても、C1 は `tokens`・`ast` しかできない。Resolver・Loader・TypeChecker・Compiler・Verifier・Serializer(SH3)、HIR/MIR/SSA/最適化(SH4)は未移植で、**全機能の自己コンパイルではない**。C0→C1→C2→C3 の固定点は SH3 以降。
- **残る差(隠さない)**: (1) 型パラメータ境界 `[T: Iface]` の構文は C1 の Parser も受理して C0 と一致する(Issue #83。以前の既知の差は解消)。C1 の型検査・単相化の境界は SH3(#79)で未移植。(2) 入れ子の深さは C1 が浅く(括弧 約81段・`if` 65段・`case` 61段・`do` 54段)、超えると `LUMA-R002`。(3) 未割当て符号位置(Cn)を含む文字列の `tokens` テキスト出力。(4) 構造体の `with` は C0 の文法にも無い。
- 計測した実行時間は教材 `docs/lessons/sh2-completion.md`。

## SH3 の最初の縦スライス(Issue #75、ADR 0088・0091・0092)

- **できること(サブセット)**: `luma exec c1.lbc -- build FILE -o OUT.lbc` が、Int・Bool・Unit、算術・比較・論理(短絡)、ローカル変数と型推論、代入、if/while、`def`(型注釈つき)、再帰、`main`(Int か Unit)、式モード(単一の式)を、C0 と**バイト一致する `.lbc`** にする。型エラー(`LUMA-T001`〜`T009`・`T012`)・修飾名(`T046`)・字句・構文エラーの診断(code・位置・文言)・終了コード2が C0 と一致する。`exec` した結果と trap(0除算・再帰上限)も一致する。差分テスト(範囲内39件・診断42件・範囲外22件(#76 で文字列・配列などが範囲内になり、今は17件)・`examples/` と `bench/` の8件)と変異テスト(39件、全件検出)で確かめた。`--disable-gems` で動き、C1 の `build` は Ruby 製の Lexer・Parser・Resolver・型検査・Compiler・Loader・AST を読み込まない。
- **範囲外(「未対応」と表示して終了コード2。成功を装わない)**: 文字列・補間・配列・構造体・列挙型・`case`・`try`・`defer`・`do` ブロック・`module`・`require`・`interface`・`impl`・ジェネリック関数・型適用・メソッド・フィールド・組込み関数・コンストラクタ・`Result` を返す `main`。`examples/` のうち範囲内は `arithmetic`・`functions`・`egraph`・`egraph_compare`・`mir`・`opt` の6件で、残りの23件は「未対応」。
- **全機能の自己コンパイルではない**: C1 のソース自身が範囲外の構文を使うので、**C0→C1→C2→C3(固定点)はまだできない**。Verifier・Loader・HIR/MIR/SSA(SH4)・文字列以降の命令は未移植。
- **残る差・制約(隠さない)**: (1) 範囲内の型エラーと、それより後ろの範囲外の構文が両方ある入力では、C0 は型エラーを出し、C1 は「未対応」を出す(ADR 0088 決定1)。(2) C0 の組込み関数・コンストラクタの名前の表を `symbols.lm` に写したので、C0 に増えたら追従が要る。(3) 単相化の上限を C0 で 32→128 に上げた(ADR 0088 決定5)。(4) C1 の `build` は小さい入力で約1秒(Ruby 製 VM の上)。

## SH3 の第2の縦スライス(Issue #76、ADR 0093・0094・0095)

- **できること(サブセット)**: #75 の範囲に、**文字列(補間を含む)・Bytes・`Array[T]`(リテラル・空の宣言 `xs: Array[Int] = []`・添字・`push`・`set`・`len`・`pop`)・`Map[K, V]`(`Map[K, V]()`・`set`・`get`・`has`・`remove`・`len`・`keys`。キーは Int・String・Bool)・文字列と Bytes の組込み関数10個**(`bytesize`・`scalar_count`・`to_bytes`・`byte_length`・`bytes_get`・`bytes_slice`・`bytes_concat`・`bytes_from_array`・`string_from_utf8`・`byte_array`)を足した。`pop`・`get`・`string_from_utf8` の結果 `Option[T]` は、列挙型表に単相化して載せる(型注釈・`case` で使うのは #77)。`luma exec c1.lbc -- build FILE -o OUT.lbc` の `.lbc`(命令・定数表・配列型表・Map型表・列挙型表)・診断・終了コードが C0 と一致する。`exec` した結果と trap(範囲外の添字・負の添字・`set` の範囲外・`bytes_get`・`bytes_slice` の範囲外・`bytes_from_array` の範囲違反)も一致する。差分テスト(範囲内52件・診断62件・範囲外13件・`examples/` の4件)と変異テスト(65件、全件検出)で確かめた。
- **`examples/` と `stdlib/`**: 一致するのは `strings`・`arrays`・`mir_array`・`mir_string` の4件(#75 の6件と合わせて10件)。残りの `examples/` と `stdlib/` 全件は `module`・`require`・`case`・`struct`・`enum` などを使うので、C1 は「未対応」と表示して終了コード2(差分テストで検査)。
- **範囲外(「未対応」と表示して終了コード2。成功を装わない)**: 型注釈の `Option[T]`・`Result[T, E]`、`Some`/`None`/`Ok`/`Err`、構造体・列挙型・`case`・`try`・`defer`・`do` ブロック(メソッド `each` を含む)・`module`・`require`・`interface`・`impl`・ジェネリック関数・型適用(`Map` 以外)・Host の組込み関数(`host_*`・`open_resource`・`close_resource`)。
- **全機能の自己コンパイルではない**: C1 のソース自身が Host の組込み・`Option`・列挙型・構造体を使うので、**C0→C1→C2→C3(固定点)はまだできない**。Verifier(#81)・Loader(#78)・HIR/MIR/SSA(SH4)は未移植。
- **残る差・制約(隠さない)**: (1) C0 が受理する型注釈の `Option[T]` などを含む入力は、C1 は「未対応」(ADR 0093 決定3)。(2) 範囲内の型エラーと、それより後ろの範囲外の構文が両方ある入力では、C0 は型エラーを出し、C1 は「未対応」を出す(ADR 0088 決定1)。(3) C0 の組込み関数・コンストラクタの名前と署名の表を `symbols.lm` に写したので、C0 に増えたら追従が要る。(4) C1 の `build` は遅い(Ruby 製 VM の上。字句・構文が支配的で、約1KB/秒。小さい入力で約1秒)。

## 段階ごとの前提

- SH0(この段階): 決定的な `.lbc`、`exec` がコンパイラ部品を読み込まない検査、`bootstrap/`・`compiler/`・この表。
- SH1: `File` 型・バッファ・`read_line`・`read_text` の置換・`puts` の fd 1 化・札方式の廃止は実装済み(ADR 0069〜0071、暫定)。`copy`・`BufReader[R]` は #36 の後。
- SH2〜SH4: 上の表の「未移植」を、段階ごとに「移植済み」へ更新する。
