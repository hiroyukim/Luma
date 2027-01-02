# Diagnostic code一覧

codeは安定識別子。意味を変えず、廃止しても再利用しない。命名はIssue #6の暫定案に従う(ADR 0002・0003・0004)。

| code | 区分 | 意味 |
|---|---|---|
| LUMA-L001 | 字句 | 字句エラー(Lexer) |
| LUMA-L002 | 字句 | 字句エラー(Lexer) |
| LUMA-L003 | 字句 | 文字列リテラルまたは `#{` 補間が閉じていない(生の改行を含む)(ADR 0012) |
| LUMA-L004 | 字句 | 文字列中の未知のエスケープ(ADR 0012) |
| LUMA-C001 | CLI | `luma exec`・`luma run` の `--` の後の引数が、UTF-8として不正なバイト列(ADR 0067)。位置は無く、`argument N after '--' is not valid UTF-8`(N は1始まり)。終了コード2、プログラムは実行しない |
| LUMA-P001 | 構文 | 構文エラー(Parser) |
| LUMA-P002 | 構文 | 構文エラー(Parser) |
| LUMA-P003 | 構文 | 構文エラー(Parser) |
| LUMA-R001 | 実行時trap | ゼロ除算(`/` と `%`) |
| LUMA-V001 | Verifier | 未知のopcode |
| LUMA-V002 | Verifier | オペランド不正(定数表・ローカルslot・関数表の範囲外、必要なオペランドが無い、不要なオペランドがある、`ARRAY_POP` のオペランドが列挙型表に無い・対象配列の要素型 T の `Option[T]`(変種は `Some(T)`・`None` の順)でない。ADR 0059) |
| LUMA-V003 | Verifier | スタック不足(関数内のRETURNで値が無い場合を含む) |
| LUMA-V004 | Verifier | HALT/RETURN時の最終値が1個でない(RETURN_UNWINDは先頭の値より下の値を許す。ADR 0019) |
| LUMA-V005 | Verifier | HALTで終わらない、HALT後に命令がある、または関数がRETURNせずに末尾を越える |
| LUMA-V006 | Verifier | spans表と命令列の長さが違う |
| LUMA-R002 | 実行時trap | 再帰の深さ上限(1000フレーム、`main` を含む)超過。位置は上限に達した呼出し式(ADR 0008・0011) |
| LUMA-V007 | Verifier | 分岐先が同じ関数の命令でない(範囲外・負数・整数でない・オペランド無し)(ADR 0011) |
| LUMA-V008 | Verifier | 分岐の合流でスタックの高さまたは型が一致しない |
| LUMA-V009 | Verifier | 未初期化の可能性があるローカルの読み出し |
| LUMA-V010 | Verifier | CALLの引数個数が関数の引数の数と違う |
| LUMA-V011 | Verifier | 関数表の不正、関数内のHALT、入口コードのRETURN/RETURN_UNWIND、`top_locals` の不正 |
| LUMA-V012 | Verifier | 命令のオペランドの型が合わない(条件がBoolでない、戻り値の型違い、CALL引数の型違い、StringとBytesの取り違え)(ADR 0011・0012) |
| LUMA-V013 | Verifier | 構造体表の不正(名前の重複・組込み型名との衝突・フィールド名の重複・未知の型)(ADR 0013) |
| LUMA-V014 | Verifier | 配列型表・Map型表の不正(配列型・Map型でない項目、要素型・値の型が未知、Mapのキー型が Int・String・Bool でない)(ADR 0017・0061) |
| LUMA-V015 | Verifier | 列挙型表の不正(名前の重複・組込み型名や構造体名との衝突・コンストラクタ名の重複・未知の型)(ADR 0018) |
| LUMA-R004 | 実行時trap | 検証を通った列で、別のコンストラクタの引数を読んだ(`GET_VARIANT_FIELD`、MIRの `VariantField`)。コンパイラは出さない列を守る(ADR 0018・0039) |
| LUMA-W001 | 警告 | パターンの束縛が外側のローカルを隠す。Spanは束縛の名前(ADR 0016) |
| LUMA-W002 | 警告 | 網羅済みなのに `else` がある。Spanは `else` の腕(ADR 0016) |
| LUMA-W003 | 警告 | ブロック引数が外側のローカルを隠す。Spanは引数の名前(ADR 0021) |
| LUMA-R003 | 実行時trap | 配列の添字の範囲外(`values[i]`、`values.set(i, v)`)。位置は添字式または呼出し式(ADR 0017) |
| LUMA-P004 | 構文 | `if`/`while`/`def`/`module` を閉じる `end` が無い(ADR 0009・0023) |
| LUMA-P005 | 構文 | 期待したトークンが無い(`require` の後が補間のない文字列リテラルでない場合を含む、ADR 0024。名前・`:`・型・`=`・文区切り)。`module` の名前が大文字で始まらない、修飾名 `M::f` の `::` の前後に空白がある・関数名が無い・直後に `(` が無い(ADR 0009・0023) |
| LUMA-P006 | 構文 | 置けない位置の `def`・`module`、`module` の中の `def` 以外、または `def` の後のトップレベルの `def`/`struct`/`enum`/`module` 以外(ADR 0009・0023) |
| LUMA-P007 | 構文 | 比較演算子の連鎖(`a < b < c`)。比較は非結合(ADR 0005・0009) |
| LUMA-P008 | 構文 | 型パラメータの境界が複数: `[T: A + B]`(Spanは `+`)、`[T: A, B]`(境界の後に境界なしの型パラメータが続く。Spanはその名前。境界なしを先に書く)。初版は型パラメータごとに境界1つ(ADR 0080・0085) |
| LUMA-P009 | 構文 | 型パラメータの境界が単純なインターフェース名でない(`[T: Array[Int]]`・`[T: (Int) -> Int]`)。Spanは境界の先頭。`[T: ]`・`[: Iface]`・`[T: 1]` は P005(ADR 0085) |
| LUMA-T001 | 型検査 | 型の不一致(演算のオペランド、代入の初期値、引数)。`try` のオペランドが `Result` でない場合も含む(ADR 0008・0010・0019) |
| LUMA-T002 | 型検査 | 未定義の変数・関数・型名 |
| LUMA-T003 | 型検査 | 未初期化の読み出し(全到達経路で代入されていない) |
| LUMA-T004 | 型検査 | 再代入での型変更 |
| LUMA-T005 | 型検査 | 同一領域での再宣言(変数、引数、関数)。列挙型名・コンストラクタ名の重複と、コンストラクタ名を変数・引数・束縛・関数の名前に使うこと、パターン内の同名の束縛も含む(ADR 0018)。モジュール名の重複、型名(構造体・列挙型・組込み型)と同じモジュール名、モジュール内の関数名の重複、モジュールの関数をコンストラクタと同じ名前にすることも含む(ADR 0023) |
| LUMA-T006 | 型検査 | `if`/`elsif`/`while` の条件が `Bool` でない |
| LUMA-T007 | 型検査 | 戻り型の不一致、または全到達経路で値を返さない |
| LUMA-T008 | 型検査 | `if` と `else` の型の不一致、または `else` の無い `if` の本体が `Unit` でない。`case` の腕の型の不一致、および文として使う(末尾以外の)`case` の腕が `Unit` でない場合も含む(ADR 0016・0018) |
| LUMA-T009 | 型検査 | 引数の数の不一致(コンストラクタの引数の個数、引数を取るコンストラクタを括弧なしで使うことも含む。配列の `push`/`set`/`len`/`pop` の引数の個数。`len`・`pop` は引数なし。ADR 0059) |
| LUMA-T010 | 型検査 | 予約(未使用。`Unit` を値として使う位置の誤用。M4では該当する文法がない) |
| LUMA-T011 | 型検査 | 予約(未使用。単相化の上限超過、ADR 0006。ジェネリクスはM4の範囲外) |
| LUMA-T012 | 型検査 | `main` が無い(モジュールの中の `main` は入口にならない)、引数がある、ジェネリックである(`def main[T]`)、または戻り型が `Int`・`Unit`・`Result[Unit, Error]` のどれでもない(`run` のエントリ検査、ADR 0011・0022・0025) |
| LUMA-T013 | 型検査 | 構造体のフィールド名の重複、または予約されたフィールド名 `new`(ADR 0013) |
| LUMA-T014 | 型検査 | 生成式 `Name.new(...)` のフィールドの未知・重複・不足・宣言順でない並び(ADR 0013) |
| LUMA-T015 | 型検査 | 構造体に存在しないフィールドの参照(ADR 0013) |
| LUMA-T016 | 型検査 | 非網羅の `case`(不足するコンストラクタ名を表示)。Spanは `case` 式全体(ADR 0016・0018) |
| LUMA-T017 | 型検査 | 到達不能・重複した腕(すでに現れたコンストラクタ)。Spanはパターン(ADR 0016・0018) |
| LUMA-T018 | 型検査 | パターンが対象の型と合わない(対象が列挙型でない、未知のコンストラクタ、別の列挙型のコンストラクタ、引数の個数違い)(ADR 0016・0018) |
| LUMA-T019 | 型検査 | `try` が `Result` を返す関数の外にある(戻り型が `Result[...]` でない関数、トップレベルの式)。Spanは `try(...)` 全体(ADR 0016・0019) |
| LUMA-T020 | 型検査 | `try` が `do` ブロックの中にある(Resultを返さない関数でも、T019より先に拒否する)。Spanは `try(...)` 全体(ADR 0016・0021) |
| LUMA-T021 | 型検査 | `try` のオペランドのエラー型が、関数のエラー型と完全一致しない(暗黙の変換なし)。Spanはオペランド(ADR 0016・0019) |
| LUMA-T022 | 型検査 | 単相化の上限: 多相再帰(自分自身を異なる型引数で参照する `enum`・`struct`)、または具体的な型の総数が上限32を超える。ジェネリックな関数では、自分自身を異なる型引数で呼ぶ多相再帰、特殊化の総数が上限256を超える、特殊化が別の特殊化を呼んで深さ8を超える(ADR 0006・0022)。Spanは呼出し `f[...](...)` 全体 |
| LUMA-T023 | 型検査 | 1つの宣言(`enum`・`struct`・ジェネリックな `def`)の型パラメータが4個を超える。Spanは宣言全体(ADR 0016・0019・0022) |
| LUMA-T024 | 型検査 | 型引数の不正(`Array` の型引数が1個でない、`Map` の型引数が2個でない、`Array` と列挙型以外に型引数がある、列挙型・ジェネリックな構造体の型引数の個数が型パラメータと合わない(`Pair[Int].new(...)`・型引数なしの `Pair.new(...)`・ジェネリックでない構造体への型引数。生成式のSpanは式全体)、型引数なしの `Option`、ジェネリックな関数の型引数の個数違いと型引数の省略、ジェネリックでない関数への型引数)(ADR 0017・0019・0022・0061) |
| LUMA-T025 | 型検査 | 空配列リテラル `[]` の要素型を決められない(型付きのローカル宣言の初期値以外)(ADR 0017) |
| LUMA-T026 | 型検査 | 型パラメータを決められない: 引数のない `None`、`Ok(1)` の `E`、`Err("e")` の `T` などを、期待される型(型注釈・引数・戻り型・フィールド)の無い位置で使った(ADR 0019) |
| LUMA-T027 | 型検査 | `defer` の本体の型が `Unit` でない。Spanは本体の最後の文(ADR 0020) |
| LUMA-T028 | 型検査 | `defer` の本体に `return` がある。Spanは `return` 文(ADR 0020) |
| LUMA-T029 | 型検査 | `defer` が関数の外(式だけのプログラム)にある、または別の `defer` の本体の中にある。Spanは `defer` 文全体(ADR 0020) |
| LUMA-T040 | 型検査 | `try` が `defer do ... end` の本体の中にある(Resultを返す関数でも、返さない関数でも拒否)。Spanは `try(...)` 全体(ADR 0020)。T020(`do` ブロック内の `try`)とは別の番号 |
| LUMA-T041 | 型検査 | `defer` が `do` ブロックの中にある(deferは関数に属し、ブロックの終了ごとには実行しない)。Spanは `defer` 文全体(ADR 0021) |
| LUMA-T042 | 型検査 | `return` が `do` ブロックの中にある(非局所returnは導入しない)。Spanは `return` 文(ADR 0021)。T028(defer本体のreturn)とは別の番号 |
| LUMA-T043 | 型検査 | 関数型の誤用: 末尾の仮引数以外の位置(他の仮引数・戻り型・ローカルの型注釈・構造体のフィールド・型引数)に関数型を書いた、またはブロック引数を呼出し以外(値として読む・代入・引数)に使った(ADR 0021) |
| LUMA-T044 | 型検査 | ブロックの有無の不一致: ブロックを取る関数・`each` をブロックなしで呼んだ、ブロックを取らない関数・コンストラクタ・ブロック引数・`push`/`set`/`len`/`pop` にブロックを渡した。Spanはブロックまたは呼出し(ADR 0021) |
| LUMA-T045 | 型検査 | ジェネリックな関数名に添字の形 `f[Int]` を書いたが、直後に `(` が無い(型適用は呼出しとして `f[Int](x)` と書く)。Spanは `f[Int]`(ADR 0016 第1節・0022) |
| LUMA-T046 | 名前解決 | 修飾名 `M::f(...)` のモジュール `M` が未定義。Spanはモジュール名 `M`(ADR 0023)。型検査の前に報告する |
| LUMA-T047 | 名前解決 | モジュール `M` に関数 `f` が無い(トップレベルの関数や、別のモジュールの関数も含む)。Spanは修飾名 `M::f`(ADR 0023) |
| LUMA-T048 | 読込み | `require` のパスの形が不正(`..`・絶対パス・`.`・空の区間・大文字・拡張子・`std` だけ)。Spanはパスの文字列リテラル。ファイルは読まない(ADR 0024) |
| LUMA-T049 | 読込み | `require` したファイルが読めない(標準ライブラリrootにもプロジェクトrootにも無い)。Spanはパスの文字列リテラル(ADR 0024) |
| LUMA-T050 | 読込み | require循環(自己require・入口ファイルへのrequireを含む)。Spanは循環を閉じる `require` 文、メッセージに経路 `a -> b -> a`(ADR 0024) |
| LUMA-T051 | 読込み | requireされたファイルのトップレベルに、`def`・`struct`・`enum`・`module`・`require` 以外(式文など)がある。実行はしない。Spanはその項目(ADR 0024) |
| LUMA-T052 | 読込み | Loaderを通していないProgramに `require` が残っている(型検査・評価器へ直接渡した)。Spanは `require` 文(ADR 0024) |
| LUMA-T060 | 型検査 | `impl` のインターフェースが未定義(構造体・列挙型の名前を書いた場合も)。Spanは `impl` の直後のインターフェース名(ADR 0026) |
| LUMA-T061 | 型検査 | `impl` の対象の型が、利用者の構造体・型パラメータなしの列挙型でない(`Int`・`String`・`Array[T]`・`Option`・`Result` など。暫定の孤児規則)。Spanは対象の型(ADR 0026) |
| LUMA-T062 | 型検査 | 同じ型とインターフェースの組に `impl` が2つある。Spanは2つ目の `impl` 全体(ADR 0026) |
| LUMA-T063 | 型検査 | `impl` のメソッドがインターフェースに宣言されていない。Spanはメソッドの `def` 全体(ADR 0026) |
| LUMA-T064 | 型検査 | `impl` がインターフェースのメソッドを実装していない(不足するメソッド名をメッセージに列挙)。Spanは `impl` 全体(ADR 0026) |
| LUMA-T065 | 型検査 | `impl` のメソッドの署名(`self` を除く仮引数の型・戻り型)がインターフェースと一致しない。Spanはメソッドの `def` 全体(ADR 0026) |
| LUMA-T066 | 型検査 | 型が実装する複数のインターフェースに同名のメソッドがあり、`value.name(...)` が曖昧。Spanはメソッド呼出し全体(ADR 0026) |
| LUMA-T067 | 型検査 | インターフェースの名前を型として使った(仮引数・戻り型・フィールド・ローカルの型注釈・`impl` の対象)。Spanは型の記述(ADR 0026) |
| LUMA-T068 | 型検査 | `impl` のメソッドが型パラメータを持つ。Spanはメソッドの `def` 全体(ADR 0026) |
| LUMA-T069 | 型検査 | `Map` のキー型が `Int`・`String`・`Bool` のどれでもない(`Bytes`・`Unit`・構造体・列挙型・`Array`・`Map` など)。型注釈 `Map[K, V]` と `Map[K, V]()` の両方。Spanはキー型の記述(ADR 0058・0061) |
| LUMA-T070 | 型検査 | **廃止(欠番として残す)**。Issue #73 では、境界つき型パラメータを「未対応」として拒否していた。Issue #74 で実際の検査(T060・T071・T001)に置き換えた(ADR 0087) |
| LUMA-T071 | 型検査 | 境界つき型パラメータ `[T: Iface]` の型引数が `Iface` を `impl` していない(組込み型・`Array[..]`・別のインターフェースだけを実装する型を含む)。Spanは呼出し式全体 `f[Type](...)`(ADR 0080・0087)。境界の名前が未定義・インターフェースでないときは、既存の LUMA-T060(Spanは境界の名前)。境界のないメソッド呼出しは、既存の LUMA-T001(Spanは呼出しの対象 `x`)
| LUMA-R005 | 実行時trap | `close_resource` に、開いていない(未取得・閉じ済み)ハンドルを渡した。位置は呼出し式(ADR 0020) |
| LUMA-R006 | 実行時trap | `bytes_get` の位置、または `bytes_slice` の開始位置・長さが範囲外(`0 <= start`、`0 <= len`、`start + len <= 長さ`)。位置は呼出し式(ADR 0057・0062) |
| LUMA-R007 | 実行時trap | `bytes_from_array` の要素が 0〜255 でない。位置は呼出し式(ADR 0057・0062)。不正なUTF-8 は trap ではなく `string_from_utf8` が `None` を返す |
| LUMA-R008 | 実行時trap | `host_exit` の code が 0〜255 でない。位置は呼出し式(ADR 0073・0074) |
| LUMA-V016 | Verifier | `DEFER`/`DEFER_END` の領域の不正: 本体の中の `RETURN`/`RETURN_UNWIND`/`HALT`/別の `DEFER`、本体の内外をまたぐ分岐、対応する `DEFER` が無い `DEFER_END`、本体の前後でスタックが変わる(ADR 0020)。`DEFER` のオペランドが後ろの `DEFER_END` でない場合は V002 |
| LUMA-V017 | Verifier | ブロックの領域・表の不正: ブロック型表の項目が関数型でない・未知の型を含む、対応する `MAKE_BLOCK` が無い・重複する `BLOCK_END`、本体どうしが入れ子でない重なり、本体の中の `RETURN`/`RETURN_UNWIND`/`HALT`/`DEFER`/`DEFER_END`、本体の内外をまたぐ分岐、本体が結果の値をちょうど1つ残さない(ADR 0021)。オペランドの不正は V002 |
| LUMA-V018 | Verifier | ブロック本体の `STORE_LOCAL` が、共有する外側のローカルの型を壊す: `MAKE_BLOCK` の時点で型が決まっているslotへの型違いの代入、または本体が書いたslotへ(本体の内外を問わず)型の異なる代入がある(ADR 0054) |
| LUMA-H001 | HIR/MIR | HIR・MIRの経路が未対応の構文・型(`Bytes`と`Bytes`を使う組込み、Hostを使う組込み、`Bytes` をpayloadに持つ列挙型、利用者のジェネリックな列挙型、ブロック付きメソッド・`Bytes` の配列、`Map`(型・`Map[K, V]()`・メソッド。ADR 0061)、ジェネリクス、`do` ブロック、Hostを使う組込み関数(`open_resource`/`close_resource` を除く)など)。Spanは該当ノード。`luma hir`・`luma ir`・`luma run --via mir|mir-interp` が報告する(ADR 0027)。文字列(`String`・補間・`bytesize`・`scalar_count`)は #31 で対応した(ADR 0030)。配列(`Array[T]`・リテラル・添字・`push`/`set`)は #32 で対応した(ADR 0033)。構造体(宣言・`Name.new`・フィールド参照)は #33 で対応した(ADR 0035)。`Bytes` を持つフィールド、列挙型を挟まない自己参照の構造体は引き続き対象外。列挙型(宣言・コンストラクタ・`case/in`・`Option`/`Result`の生成と照合。`defer` は除く)は #34 で対応した(ADR 0039)。`try(expr)` は #38 で対応した(ADR 0041。新しい診断codeは無い)。`defer` と資源の組込み(`open_resource`/`close_resource`)は #39 で対応した(ADR 0048・0049。MIR検証の M017・M018 を追加)。`interface`/`impl` とメソッド呼出しは #42 で対応した(ADR 0050。新しい診断codeは無い。`Bytes` を使うメソッド・構造体は引き続き対象外) |
| LUMA-M001 | MIR検証 | ブロックに終端(jump/branch/return/trap)が無い(ADR 0027) |
| LUMA-M002 | MIR検証 | entryから到達できないブロックがある(ADR 0027) |
| LUMA-M003 | MIR検証 | jump/branchの先、またはentryのブロックが存在しない(ADR 0027) |
| LUMA-M004 | MIR検証 | 値(ValueId)を、全経路で定義される前に使っている(ADR 0027) |
| LUMA-M005 | MIR検証 | 同じValueIdを2回定義している(ADR 0027) |
| LUMA-M006 | MIR検証 | 同じBlockIdのブロックが2つある(ADR 0027) |
| LUMA-M007 | MIR検証 | 存在しないローカル・関数・エントリ関数への参照、呼出しの引数個数の不一致(ADR 0027) |
| LUMA-M008 | MIR検証 | 型の不一致(branchの条件がBoolでない、returnの値が戻り型でない、代入先・引数の型違い)(ADR 0027) |
| LUMA-M009 | MIR検証 | 関数の形式に合わない命令(SSA形式に LoadLocal/StoreLocal、可変ローカル形式に Phi/Param)(ADR 0028) |
| LUMA-M010 | MIR検証 | SSAのphiの入力が、そのブロックの前任ブロックとちょうど1対1でない(不足・余分)(ADR 0028) |
| LUMA-M011 | MIR検証 | SSAのphiがブロックの先頭にない、またはentryブロックにある(ADR 0028) |
| LUMA-M012 | MIR検証 | SSAで、値の使用がその定義に支配されていない(同じブロックでは定義が先。phiの入力は前任ブロックの出口での使用)(ADR 0028) |
| LUMA-M013 | MIR検証 | ヒープ参照型(`Ref[String]`・`Ref[Array[T]]`・`Ref[構造体]`)と即値型の取り違え: `Const`の型・`Unary`/`Binary`のオペランドがRef型、`NewString`/`Concat`/`ToS`の結果型が`Ref[String]`でない、`Concat`の部分・`StrMeasure`の入力が`Ref[String]`でない、`StrMeasure`の結果が`Int`でない、`NewArray`の結果型が配列型でない、`ArrayGet`/`ArrayPush`/`ArraySet`の対象が配列型でない、`NewStruct`の結果型・`FieldGet`の対象が構造体型でない、`NewVariant`の結果型・`IsVariant`/`VariantField`の対象が列挙型でない(ADR 0030・0033・0035・0039)。値の型の不一致(代入・引数・return・phi・branch)は従来どおりM008 |
| LUMA-M014 | MIR検証 | 配列の要素型の不一致: `NewArray` の要素・`ArrayPush`/`ArraySet` の値の型が配列の要素型と違う、`ArrayGet` の結果型が要素型と違う(ADR 0033)。対象が配列型でない・`NewArray` の結果型が配列型でないのは M013(Ref型と即値型の取り違え)、添字が `Int` でない・push/setの結果がUnitでないのは M008 |
| LUMA-M015 | MIR検証 | 構造体のフィールドの不一致: `NewStruct` のフィールド値の個数・型が宣言と違う、`FieldGet` の添字が範囲外・名前が宣言と違う・結果の型がフィールドの型と違う(ADR 0035)。対象が構造体型でない・`NewStruct` の結果型が構造体型でないのは M013 |
| LUMA-M016 | MIR検証 | 列挙型のコンストラクタ・payloadの不一致: `NewVariant` のpayloadの個数・型が宣言と違う、`NewVariant`/`IsVariant`/`VariantField` の `variant` が範囲外・`constructor` が宣言の名前と違う、`VariantField` の添字が範囲外・結果の型がpayloadの型と違う(ADR 0039)。対象が列挙型でない・`NewVariant` の結果型が列挙型でないのは M013。`IsVariant` の結果がBoolでないのは M008 |
| LUMA-M017 | MIR検証 | `DeferPush` の不一致: 呼出し先が無い・`defer_body` の関数でない、引数の個数・型が本体の仮引数と違う、登録の結果や本体の戻り型がUnitでない(ADR 0048・0049)。コンパイラの内部不変条件で、利用者のプログラムの誤りでは起きないはず |
| LUMA-M018 | MIR検証 | deferの本体の関数を `Call` で呼ぶ、または本体の中に `DeferPush`(deferのネストは T029 で拒否済み)(ADR 0048・0049) |
| LUMA-M019 | MIR検証 | `MakeBlock` の不一致: 呼出し先が `block_body` の関数でない、結果の型が、本体の仮引数と戻り型から決まる関数型(`Fn[...]`)と違う(ADR 0052)。コンパイラの内部不変条件 |
| LUMA-M020 | MIR検証 | `CallBlock` の不一致: 閉包の値が関数型でない、引数の個数・型が関数型と違う、結果の型が関数型の戻り型と違う(ADR 0052)。コンパイラの内部不変条件 |
| LUMA-M021 | MIR検証 | `block_body` の関数の誤用: `Call` で呼ぶ、`defer_body` と兼ねる、共有するローカル(`captures`)が本体のローカルに無い、本体でない関数が `captures` を持つ(ADR 0052)。配列の長さ `ArrayLen` の型の不一致は M013(対象が配列でない)・M008(結果がIntでない) |

L・Pの個別の意味は `lib/luma/lexer.rb`・`lib/luma/parser.rb` のメッセージが正。ここでは区分のみ示す。
trapに付加された失敗(defer中の追加失敗、ADR 0020)は、診断の `notes` に入り、stderrに `  note: ...` の行として続く。
重大度はerror。ただし `LUMA-W` で始まるcodeは警告(severity warning)で、実行を止めない。診断はstderr、終了コードはコンパイル・検証不正2、trap 1。
警告は `file.lm:行:列: warning[LUMA-W002]: ...` の形でstderrに出し、続けて実行する(`run` と `build`)。

e-graph(M9、ADR 0031・0032)は、利用者向けの新しい診断codeを持たない。探索の上限(ノード数・反復数・時間)による打切りは診断ではなく、`luma ir --egraph` の最適化ログの `search-stopped` 項目と `extract` 項目の理由に出る(誤コンパイルではなく「探索を終了した」だけで、結果は元のまま、または打切りまでに得た正しい等式による)。書き戻し後のMIRが検証に通らないのは実装バグで、既存の `LUMA-M001`〜`M021` で報告する。

Host の fd 操作・`host_args`・取り出し関数(SH0、ADR 0066)は、新しい診断codeを持たない。失敗は trap ではなく負の `Int`(`-r` が種別コード)で返す。引数の型・個数の誤りは `LUMA-T001`・`LUMA-T009`、新しい命令の検証は `LUMA-V001`〜`V003`・`V012`、MIR化は未対応で `LUMA-H001`。

`Std::IO.puts` の fd 1 化と札方式・`host_write_line` の廃止(SH1 の単位3、ADR 0071)は、新しい診断codeを持たない。廃止した組込みの呼出しは、組込みの表に無いので未定義の関数として型検査が拒否する。廃止した命令(`HOST_WRITE`・`HOST_READ`・`HOST_TAKE`・`HOST_ERROR`)を含む `.lbc` は `LUMA-V001`。標準出力への書込みの失敗は診断にならず、`puts` が捨てる(暫定)。
