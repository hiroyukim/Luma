# ADR 0085: 境界つき型パラメータの Parser と AST(C0)、複数境界の拒否(Issue #73、暫定)

日付: 2026-12-26 / 状態: 承認済み(2026-12-27、luma-cycleが自動承認。ユーザー委任。後から覆せる)。根拠: ADR 0080(決定 #36、未決1・4)、ADR 0022・0026、Issue #73。仕様(`docs/spec/`)は書き換えない。**決定のみ。型検査は含まない。**

## 決めたこと(ADR 0080 にない判断)
1. **AST**: `AST::Def` に `bounds` を足した。`type_params`(名前の文字列の列)はそのままで、`bounds` は同じ長さの列(境界なしは `nil`、ありはインターフェース名の `TypeRef`。Span つき)。名前の列を変えないのは、既存の型検査・単相化が名前の列を使うため。`Def#bounded?` を足した。境界なしの `Def` の `bounds` は `[nil, ...]`(型パラメータ数だけ)。
2. **`ast`**: 子ノードは `境界の TypeRef…、Param…、戻り型、本体` の順(ソース上の順)。`--json` は境界があるときだけ `bounds: {"T": "Iface"}` を出す。**境界のない出力は変えない**(全 `examples/*.lm` の `ast` と `ast --json` を変更前後でバイト比較し、一致を確認した)。`to_s` は `Def(f, T: Shape, ...)`。
3. **診断**: 新しい code は次の3つ(`docs/diagnostics.md`)。`LUMA-P008` 複数の境界、`LUMA-P009` 境界が単純なインターフェース名でない(型引数つき・関数型)、`LUMA-T070` 型検査は境界つきの宣言を未対応として拒否する。`[T: ]`・`[: Iface]`・`[T: 1]` は既存の `LUMA-P005`(期待したトークンが無い)で、位置は問題のトークン。
4. **`T: A, B` の扱い**: `B` は境界とも次の型パラメータとも読めるため、**境界の付いた型パラメータの後に、境界なしの型パラメータが続く形はすべて `LUMA-P008` で拒否**する(`[T: A, U]` も)。境界なしを先に書く(`[U, T: A]`)。複数境界の記法が決まる(ADR 0080 未決1)まで、黙って別の意味に解釈しないための保守的な規則で、記法が決まったら緩められる。`T: A + B` は `+` の位置で P008。
5. **列挙型**: `enum E[T: X]` の境界は受け付けない(ジェネリックな構造体・列挙型の境界は範囲外)。既存どおり `LUMA-P002`。
6. **型検査**: `check_generic_params` の先頭で `LUMA-T070`(成功するスタブにしない)。境界の検査・単相化時の検査は別 Issue。
7. **ブロック・メソッド単位の型パラメータ、推論、孤児規則、ジェネリックな構造体**は扱わない(ADR 0080 未決のまま)。

## 未決・制約
- C1(Luma 製 Parser、#66・#67)は境界を知らない。C1 は `def f[T: X]` を従来どおり P002 にし、C0 は構文として受理して `ast` に出す(差分テストの入力には境界を含めていない。C0 の AST 形が確定したので、C1 への追加は別作業)。
- 複数境界の記法(ADR 0080 未決1)は決めていない。P008 で拒否するだけ。
- 境界のインターフェース名が存在するかの検査は型検査(別 Issue)。Parser は名前だけを持つ。

## 影響
- 変更: `lib/luma/ast/syntax.rb`・`parser/definitions.rb`・`ast_printer.rb`・`typecheck/generic_functions.rb`、`docs/diagnostics.md`、README、`docs/lessons/m1-ast-command.md`。追加: `test/unit/bounded_type_params_parser_test.rb`、`test/integration/bounded_type_params_cli_test.rb`。
