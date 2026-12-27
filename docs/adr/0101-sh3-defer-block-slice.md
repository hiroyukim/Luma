# ADR 0101: SH3 の第4の縦スライス: defer と do ブロック(最小閉包)の `build` を C1(Luma)に移す(Issue #80、暫定)

日付: 2026-12-27 / 状態: 暫定(ユーザー承認待ち。Issue #80 の実装で、仕様に無い判断を下記の決定に記録した。承認されるまでは暫定で、覆る可能性がある)。根拠: `docs/spec/self_hosting.md` 3節・4節・7節 SH3・8節、設計書3.1・3.3・3.4・3.6、ADR 0016(関数型は末尾の仮引数だけ)・0020(defer)・0021(do ブロックと最小閉包)・0079(フィールド書込みなし)・0088・0093・0094・0096・0100、Issue #80。仕様(`docs/spec/`)と ADR 0090 は書き換えない。

## 何を作ったか
ADR 0100 の範囲に、次を足した。工程は変えない(字句 → 構文 → [C1 だけ: 範囲の検査] → 名前 → 型検査 → コード生成 → `.lbc`)。

| 追加した範囲 | C0(Ruby) | C1(Luma、`compiler/`) |
|---|---|---|
| `defer do ... end`(T027・T028・T029・T040・T041) | `typecheck/defer.rb`・`compiler/statements.rb` の `emit_defer` | `typecheck.lm` の `check_defer`、`codegen.lm` の `emit_defer` |
| 関数型 `(A, B) -> R`(関数の末尾の仮引数だけ。他の位置は T043) | `typecheck/blocks.rb`・`types.rb` の `Fn[...]` | `ty.lm` の `TyFn`、`typecheck.lm` の `resolve_block_type`・`resolve_type` |
| `f(x) do |a| ... end`(ブロックを取る関数の呼出し。T001・T005・T009・T042・T044・W003) | `typecheck/{blocks,expressions}.rb`・`compiler/blocks.rb` | `check_call`・`check_do_block`・`bind_block_params`、`emit_do_block` |
| `block(x)`(関数型のローカルの呼出し。T043・T044・T009) | `AST::BlockInvoke` | `check_block_invoke`、`emit_call_or_invoke`(`CALL_BLOCK`) |
| `array.each do |x| ... end` | `typecheck/arrays.rb` の `check_each`、`compiler/blocks.rb` の `emit_each` | `check_each`、`emit_each` |
| `.lbc` のブロック型表(`block_types`) | `bytecode/serializer/` | `lbc.lm` |

## 決定
1. **範囲**: 上の表。ジェネリック関数(`def f[T](..., g: (T) -> Unit)`)・module・require・interface・impl・Host の組込み(defer・ブロックの**中**にあるものも)は範囲外で「未対応」と表示して終了コード2。`[T: Iface]`(#79)・Loader(#78)には触れない。構造体の `with` は作らない。
2. **関数型の表現**: C0 は型を記号 `:"Fn[Int,Int]"` で表す(`Types.function_of`)。C1 は `Ty` に `TyFn(Array[Ty], Ty)` を足し、`name` が同じ書式(カンマ区切りで空白なし、引数なしなら戻り型だけ `Fn[Unit]`)を作る。関数型は関数の末尾の仮引数の型にだけ現れる(それ以外の位置の関数型は T043。入れ子も T043)。**C1 の内部表現の選択で、仕様に明文は無い**。
3. **`block(x)` の型付きの印(暫定判断)**: C0 は型検査が `AST::BlockInvoke`(構文木に無い内部ノード)を作る。C1 の AST(`ast.lm`)に変種を足すと、`ast_print.lm` など他の Issue(#78・#79)が触るファイルに波及するので、**型付きの木だけで、`NCall` の `block` に `NBlockParam`(構文木の `NCall` には現れない)を印として置く**(`typed.lm` の `invoke_node`・`is_invoke`)。構文木と `ast` の出力は変えない。
4. **型検査の文脈**: C0 の `@in_block`・`@in_defer` に当たる状態を、`TcState.ctx`(1要素ずつの `Array[Int]`。構造体のフィールドは書き換えない。ADR 0079)に持つ。ブロック・defer の本体を検査し終えたら、環境(`vars` の写し `VarEntry`)と代入済みの集合(`Flow`)を、入る前に戻す(C0 の `@vars.dup`・`@flow.dup`)。外側のローカルへの代入は、型だけが残る(事前代入には数えない。#50 の不変条件)。診断の順序・位置・文言は C0 と同じ(`ERRORS` の入力の期待 code は C0 の規則から手で固定した)。
5. **コード生成**: `DEFER 終端` → 本体 → `POP` → `DEFER_END` → `CONST unit`。`MAKE_BLOCK [終端, ブロック型表の添字]` → 引数を最後から `STORE_LOCAL` → 本体 → `BLOCK_END`。ブロック型表の添字は、本体を出した後に決める(内側のブロックが先に載る。C0 と同じ)。ブロックの引数と本体で作った名前の slot は、ブロックを出し終えたら元の対応に戻す(slot の番号は戻さない)。**defer の本体の slot は戻さない**(C0 と同じ。型検査が外へ出さない)。`each` は C0 と同じ展開(配列・閉包・添字を隠し slot、長さは反復ごとに `ARRAY_LEN`)。
6. **Verifier**(ADR 0100 決定5 を維持。**コードは変えない**): `DEFER`・`DEFER_END`・`MAKE_BLOCK`・`BLOCK_END`・`CALL_BLOCK` は元から「範囲外の命令」で、関数表の型名 `Fn[...]` は範囲外の型として「未対応」になる(V011 の誤報にならない。`bk_function_with_a_block_parameter_never_given_a_block` の入力で確かめた)。ブロック型表も `MAKE_BLOCK` を持つので、表の有無を理由に足さない。**C1 の `build` は、未対応のときは検証せずに `.lbc` を書く挙動を保つ**。代わりに、C1 が書いた `.lbc` を C0 の `luma verify` が受理することをテストで確かめる。Verifier の見直しは #81。
7. **旧テストの更新(テストを弱めていない)**: #75・#76・#77 の「範囲外」入力のうち、`defer`・`do` ブロックを理由にしていたもの(`defer_statement`・`do_block_call`・`method_with_do_block`・`map_with_do_block`)は範囲内になったので外し、同じ構文の入力は #80 の入力(`test/diff_sh3_defer_inputs.rb`)へ移した。`unsupported_inside_case_arm`・`unsupported_in_struct_field_value` は、範囲外の理由を Host の組込みに替えて残した(変異の `inputs` の名前は変えていない)。変異 `subset-allows-map-do-block`・`subset-allows-method-do-block` は、その構文が範囲内になったので外した(同じ誤りは #80 の変異 `subset-skips-the-block-of-a-method-call`・`subset-skips-the-block-of-a-map-constructor` が検出する)。`examples/blocks.lm` を範囲内の一覧(`IN_SCOPE_FILES`)に足した(`examples/defer.lm`・`examples/mir_defer.lm` は Host の組込みを使うので範囲外のまま)。

## 検証
- 差分テスト(`test/integration/sh3_defer_block_diff_test.rb`): 範囲内の入力(`.lbc` がバイト一致)・警告・診断・範囲外・`examples/blocks.lm` で、`.lbc`・stderr・終了コードが C0 とバイト一致。`exec` の結果と trap が一致。変異(`sh3_defer_block_mutation_test.rb`)を全件検出。
- 全機能の自己コンパイルではない: C1 のソース自身が `module`・Host の組込み・ジェネリック enum を使うので、C0→C1→C2→C3 は未達。
