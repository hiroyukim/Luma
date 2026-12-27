# ADR 0084: Parser 後半のLuma実装と、差分テストの「範囲外」の解消(Issue #66 後半、SH2、暫定)

日付: 2026-12-26 / 状態: 承認済み(2026-12-27、luma-cycleが自動承認。ユーザー委任)。後から覆せる。根拠: `docs/spec/self_hosting.md` 7節(SH2)・8節、Issue #66、ADR 0007・0009(`ast --json`)、ADR 0013(構造体)・0016・0018(列挙型・case/in)・0020(defer)・0021(do ブロック)・0023・0025(モジュール・修飾名)・0024(require)・0026(interface/impl)、ADR 0077・0079・0083。仕様は書き換えない。

## 決めたこと
1. **範囲(縦の1単位。Issue #66 の残り全部)**: `struct`・`enum`・`module`・`require`・`interface`・`impl` の定義、`case/in`、`defer`、`do` ブロック(`xs.each do |x| ... end`・`f(x) do ... end`)、修飾名 `A::b`・`Std::IO.puts(...)`、構造体の生成 `Name.new(...)`。これで C0 の Parser が読める文法は、すべて C1 でも読める。`ast`・`ast --json` は C0 とバイト一致(診断 P001〜P007 を含む)。構造体の `with`(ADR 0079)は C0 の文法にも無く(構文が未決)、実装しない。
2. **AST の変種(`compiler/ast.lm`)**: `NStructDef`・`NFieldDecl`・`NStructNew`・`NFieldInit`・`NEnumDef`・`NVariantDecl`・`NCase`・`NCaseArm`(パターンは `Option[Node]`、`else` の腕は `None`)・`NPattern`・`NBinding`・`NDefer`・`NDoBlock`・`NBlockParam`・`NModuleDef`・`NRequire`(パス・パスの Span・全体の Span)・`NInterfaceDef`・`NMethodSig`・`NImplDef`(interface 名・その Span・型・defs)。どの変種も最後の値が `Span`(前半と同じ)。**既存の `NCall`・`NMethodCall` に `Option[Node]`(`NDoBlock`)の `block` を足した**(C0 の `block`)。修飾名は C0 と同じく `NCall` の名前の文字列(`Std::IO.puts`)で、入れ子にしない(ADR 0025)ので、変種は増やさない。`with_span`(括弧の Span)は `NCase`・`NStructNew`・ブロック付きの呼出しにも効く。
3. **読む順序・診断は C0 と同じ**。診断の code・文言・位置は C0 と同じで、新しい code は足さない(P001〜P007)。`in_body { … }` は、前半と同じく深さを保存・0・復元する `*_isolated` の小さな関数で書く。`require` の補間の検査、モジュール名の `::` の隣接検査、修飾名の `.`/`::` の隣接検査、`for`・`_`・`new` の判定(予約語にしない語)も C0 と同じ。構造体のフィールド書込み(#33)は使わない。型パラメータ制約(#36)も使わない。
4. **`ast --json` の出力(`ast_print.lm`)**: `type` は C0 のクラス名の末尾(`ModuleDef`・`InterfaceDef`・`MethodSig`・`ImplDef`。表示テキストの `Module(`・`Interface(`・`Sig(`・`Impl(` とは別)。`require` は `value`(パス)、列挙型は `params`(型パラメータ名の配列)、impl は `interface` を、`name` の前に出す(`type, span, line, column, [value|params|interface], [name], children` の順)。`name` を持つのは、C0 で `name` を持つノード(構造体・フィールド・生成・列挙型・変種・パターン・束縛・ブロック引数・モジュール・interface・メソッドシグネチャ)。子の順序は C0 の `children_of`(`CaseArm` はパターンがあれば `[パターン, 本体]`、`else` は `[本体]`。呼出し・メソッド呼出しは末尾にブロック)。
5. **差分テスト基盤の「範囲外」の仕組みは残し、今は使わない(暫定判断)**: `Corpus::OUT_OF_SCOPE` は何にも一致しない正規表現にし(`scope_of` は常に `:in`)、`DiffParserInputs::UNSUPPORTED` は空にした。`Report#ok?`・`:out_of_scope` の判定・`cli.lm` の `C1-UNSUPPORTED` の表示(他のサブコマンドや、将来 C0 に構文が増えて C1 が追いつくまでの間のため)は変えない。**撤去しなかった理由**: #73(型パラメータ境界の構文を C0 の Parser に足す)が並行しており、C0 にだけある構文を C1 が「未対応」と明示する場面が再び起きうるため。撤去は、そのときに必要になれば足し直せるが、残すコストは小さい。Parser コーパスは、全件が「一致」(`範囲外`・`未対応` は 0)であることを検査する。
6. **入力の移動**: 前半の `UNSUPPORTED` 13件を、後半の境界入力 `DiffParserInputs::BACK_HALF`(127件。正常入力と構文エラー入力)へ移し、`SOURCES`(範囲内の全入力)に統合した。`examples/` の全件(前半では範囲内の10件だけ)が `ast`・`ast --json` で一致する。
7. **変異テスト**: Parser の変異は 17 + 27 = 44件(`test/diff_parser_mutations.rb`)。前半の `case-reports-syntax-error-not-unsupported`(「未対応」の経路の変異)は、経路が無くなったので廃止し、後半の18件(構造体の生成の Span・列挙型の型パラメータ・`else` の腕・空の腕の Span・`_` パターン・括弧の Span・ブロック引数・ブロック付き呼出しの Span・修飾名の区切りと空白・モジュール名・require の補間・impl の `for`・defer の `do`・JSON の `params`/`interface`/`value`・`else` の表示)に置き換えた。変異の入力 `MUTATION` に後半の16件を足した。

## 未決・制約(推測しない)
- **#73(型パラメータ境界 `[T: Iface]`)が C0 に入ると、C0 は受理し C1 は `LUMA-P002` で拒否する**(C1 の Parser は境界を知らない)。境界つきの入力が差分テストのコーパス(examples 等)に入ると不一致になる。#73 の Issue 本文も「C1 側の対応は後から足す別作業」としている。C1 への境界の移植は別 Issue で、この ADR の範囲外。
- 括弧の入れ子は約85段まで(ADR 0083 決定8。今回の実測は 81 段で、前半の実装(main 971f740)と同じ)。同じ理由(VM の呼出し深さ 1000)で、実測の上限は `case` 61 段・`if` 65 段・`do` ブロック 54 段・呼出しの入れ子 69 段(`if`・括弧・呼出しは前半と同じ値で、後半の追加で悪化していない)。超えたら誤った出力ではなく trap(`LUMA-R002`、終了コード非0)。C0 はもっと深く読める。**差が残る**。
- 文字列の `==` が使えない(列挙型と同様)ので、`for`・`_`・`new` の判定はバイト列の比較(`lexeme_is`)。
- 性能: 実測は `docs/selfhost/status.md`・教材に記す(根拠のない上限値を決めない)。

## 影響
- 追加: `docs/adr/0084-…`、`test/integration/sh2_parser_back_half_test.rb`。変更: `compiler/{ast,parser,ast_print}.lm`、`test/diff_parser_{inputs,mutations}.rb`、`test/diff_harness.rb`(`OUT_OF_SCOPE`・`parser_mutation`)、`test/integration/sh2_parser_{corpus,mutation}_test.rb`・`diff_short_cli_test`・`sh2_main_cli_test`・`test/unit/diff_harness_test.rb`(「後半は未対応」の前提を新しい状態に更新。検査は弱めていない)、README・status・教材。
