# ADR 0089: C1(Luma製 Parser)の境界つき型パラメータ `[T: Iface]` の移植(Issue #83、暫定)

日付: 2026-12-27 / 状態: 承認済み(2026-12-27、luma-cycleが自動承認。ユーザー委任)。根拠: ADR 0080・0085・0086 決定3、`docs/spec/self_hosting.md` 7節(SH2)、Issue #83。仕様(`docs/spec/`)は書き換えない。**C1 の Parser・AST・`ast` だけ。C1 の型検査・単相化の境界は SH3(#79)で、触れない。**

## 決めたこと(ADR 0085 にない、C1 の実装上の判断)
1. **AST の形**: `NDef` を `NDef(名前, 型パラメータ名, 境界, 引数, 戻り型, 本体, Span)` にした。`境界` は `Array[Option[Node]]`(型パラメータ名と同じ長さ。境界なしは `None`、ありは `NTypeRef`)で、C0 の `Def#bounds`(`nil` / `TypeRef`)と同じ形。名前の列は変えない。
2. **出力は C0 に合わせる**: `ast` は `Def(f, T: Shape, ...)`(境界なしは名前だけ)。`--json` は、境界があるときだけ `bounds`(`{"T": "Shape"}`)を `value` の後・`name` の前に出す。子は `境界の TypeRef…、引数…、戻り型、本体`。境界なしの出力は変えない。同じ名前の型パラメータが2つあるとき、C0 の Hash と同じく、最初の位置のまま後の境界で置き換える。
3. **診断は C0 と同じ読み順・同じ位置**: `LUMA-P008`(`+`、または境界の後の境界なしの型パラメータ)、`LUMA-P009`(境界が型引数つき・関数型。Span は境界の先頭)、`[T: ]`・`[: A]`・`[T: 1]` は `LUMA-P005`、`enum E[T: X]` は `LUMA-P002`(enum は境界なしの型パラメータの読み方のまま)。
4. **C0 の癖をそのまま写す(バイト一致のため)**: C0 は「境界の後の境界なしの型パラメータ」の判定で、`,` の直後の**生の位置の次**から、改行を除いた最初のトークンが `:` かを見る(`peek` で改行を読み飛ばす前)。そのため `[T: A,\n  U: B]`(`,` の直後が改行で、境界つきの `U` が続く)は、C0 では `U` を見ずに P008 になる。C1 も同じにした(差分入力 `bound_comma_then_newline_bound`)。C0 側を直す(`peek` の後で見る)のは別判断。`T: A,` の直後が EOF のときも P008。
5. **変異テスト**: 境界の変異9件を足した(Parser 35→44件)。境界の入力は後半用の変異コーパス(`BACK_MUTATION`)へ足した。

## 未決・制約
- 複数境界の記法、推論、ジェネリックな構造体、孤児規則は扱わない(ADR 0080 未決のまま)。
- 上の4の癖(`,` と改行の直後の境界つき型パラメータが P008 になる)は、C0 の挙動の写し。望ましい挙動かは別途決める。
- 変異テストの追加で、`rake diff:mutate` と `test/integration/sh2_parser_mutation_test.rb` の時間が増える(変異1件あたり約10秒)。

## 影響
- 変更: `compiler/{ast,parser,ast_print}.lm`、`test/diff_parser_inputs.rb`(`BOUNDS`)・`test/diff_parser_mutations.rb`、`test/integration/sh2_completion_test.rb`(既知の差のテストを一致の検査へ置き換え)、docs(README、`status.md`、教材、ADR 0086 の注記)。追加: `test/integration/sh2_parser_bounds_test.rb`。
