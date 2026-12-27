# ADR 0093: SH3 の第2の縦スライス: String・Bytes・Array・Map の `build` を C1(Luma)に移す(Issue #76、暫定)

日付: 2026-12-27 / 状態: 承認済み(2026-12-27、luma-cycleが自動承認。ユーザー委任)。根拠: `docs/spec/self_hosting.md` 3節(決定的な出力)・4節(サブセット)・7節 SH3・8節(検証)、ADR 0012・0016・0017・0057・0058・0059・0061・0062(C0 の文字列・配列・Map・組込み)、ADR 0065・0068・0076・0079・0081・0088・0092、Issue #76。仕様(`docs/spec/`)は書き換えない。

## 何を作ったか
ADR 0088 の縦スライス(Int/Bool/Unit)に、次を足した。工程は変えない(字句 → 構文 → [C1 だけ: 範囲の検査] → 名前 → 型検査 → コード生成 → `.lbc`)。

| 追加した範囲 | C0(Ruby) | C1(Luma、`compiler/`) |
|---|---|---|
| String・文字列補間 | `typecheck/expressions.rb` の `check_interpolation`、`compiler/text.rb` | `typecheck.lm`・`codegen.lm`(`emit_interpolation`) |
| Bytes と組込み関数10個(`bytesize`・`scalar_count`・`to_bytes`・`byte_length`・`bytes_get`・`bytes_slice`・`bytes_concat`・`bytes_from_array`・`string_from_utf8`・`byte_array`) | `builtins.rb`(`FUNCTIONS`) | `symbols.lm`(`builtin_sig`・`builtin_opcode`) |
| `Array[T]`(リテラル・空の宣言・添字・`push`・`set`・`len`・`pop`) | `typecheck/arrays.rb`、`compiler/arrays.rb` | `typecheck.lm`・`codegen.lm` |
| `Map[K, V]`(`Map[K, V]()`・`set`・`get`・`has`・`remove`・`len`・`keys`) | `typecheck/maps.rb`、`compiler/maps.rb` | 同上 |
| `pop`・`get`・`string_from_utf8` の結果 `Option[T]`(列挙型表) | `typecheck/instantiation.rb`(単相化) | `typecheck.lm`(`instantiate_option`)・`lbc.lm`(`enums_json`) |
| 型の表と定数 | `Bytecode::Program`(`array_types`・`map_types`・`enums`)、`Serializer::Encoder` | `bytecode.lm`(`ConstStr`・`add_type`)・`lbc.lm` |

## 決定(ADR にない判断。すべて暫定)
1. **型付きの木を作る(ADR 0088 決定2 を更新)**。#75 は、型が命令を変えない範囲だったので、検査済みの AST を直接読んだ。この単位は、型で命令・表が決まる(補間の `TO_S`、配列型表・Map型表の添字、`pop`・`get`・`string_from_utf8` の列挙型表の添字、`Map` か配列かのメソッドの振り分け)ので、C0 の `TypedNode` と同じ約束の `Typed`(`typed.lm`: ノード・型・型付きの子)と、型検査の結果 `TProgram`(署名・根の `Typed`・単相化した `Option[T]` の列)を作った。子の並びは C0 と同じ(単項 `[被演算子]`、二項 `[左, 右]`、呼出し `[引数...]`、メソッド `[対象, 引数...]`、添字 `[対象, 添字]`、`if` `[条件, then, else?]` ほか。`typed.lm` の先頭に一覧)。
2. **型は構造を持つ列挙型 `Ty`**(`TyInt`・`TyBool`・`TyUnit`・`TyNever`・`TyString`・`TyBytes`・`TyArray(Ty)`・`TyMap(Ty, Ty)`・`TyOption(Ty)`)。C0 の型の記号(`:"Array[Int]"`、`:"Map[String,Int]"`、`:"Option[Int]"`)の名前の書式(型引数はカンマ区切りで空白なし)は `Luma::Ty.name` が作り、診断の文言と `.lbc` の型名はこれを使う。比較は `same`(名前の一致)。
3. **`Option[T]` は、メソッド・組込みの結果としてだけ現れる**。型注釈の `Option[T]`・`Result[T, E]`(と `Some`・`None`・`Ok`・`Err`・`case/in`・`try`)は #77 の範囲で、範囲の検査(`subset.lm`)が「Option 型」「Result 型」と表示して拒否する。つまり `x = xs.pop()` は通るが、`x: Option[Int] = xs.pop()` と、`x` の中身を取り出す `case` は「未対応」。**既知の帰結**: C0 が受理するこれらの入力を C1 は受理しない(成功を装わず「未対応」と表示して非0。差分テストでは範囲外として扱う)。
4. **組込み関数は純粋な10個だけ**。Issue 本文の「Std::Bytes/Std::Text が使う組込み5つ」(`bytes_get`・`bytes_slice`・`bytes_concat`・`bytes_from_array`・`string_from_utf8`)と、ADR 0012・0025 の5つ(`bytesize`・`scalar_count`・`to_bytes`・`byte_length`・`byte_array`)。Host の組込み(`host_open`・`host_read`・`host_write`・`host_close`・`host_args`・`host_take_error_message`・`host_take_bytes`・`host_exit`・`open_resource`・`close_resource`)は、受け入れ条件に無いので範囲外のまま(「組込み関数 NAME」と表示して未対応)。C1 自身のソースが使うので、自己コンパイル(#82)までに別の単位で足す。**(Issue の受け入れ条件を超える機能は足さない、に従った判断)**
5. **範囲の検査(`subset.lm`)の変更**: 文字列・補間・配列リテラル・添字・メソッド呼出し・`Map[K, V]()`・`String`/`Bytes`/`Array`/`Map` の型を範囲内にした。範囲外のまま: `Option`/`Result` の型、型適用(`Map` 以外)、コンストラクタ、Host の組込み、`do` ブロック(メソッドの `each` を含む)、構造体・列挙型・`case` など。メソッド呼出しは「対象 → (do ブロック) → 引数」の順に最初の範囲外を返す。`xs.each()`(ブロックなし)は C0 と同じ `LUMA-T044` を C1 の型検査が出す。
6. **単相化の順序と上限**(`Option[T]` の列挙型表は生成順): C0 の検査順をそのまま写した。`pop`・Map の `get` は、メソッドの署名を決めた時点(引数の型検査より先)、`string_from_utf8` は、引数の検査の後。上限 128(ADR 0088 決定5)を超える129個目の `Option[T]` で `LUMA-T022`(`typecheck.lm` の `max_instances`、`instantiate_option`)。
7. **Resolver(`resolver.lm`)**: 修飾名の呼出し(`LUMA-T046`)の探索を、補間の部分・配列リテラルの要素・添字・メソッドの対象と引数にも広げた(C0 は AST の全フィールドを歩く)。
8. **差分テストの基盤(`test/diff_harness.rb`)は変えない**(#81 が触る可能性があるので衝突を避ける)。実行器は `test/sh3_helpers.rb`(#75)に、入力の取り出しだけを足した(`collection_*_inputs`、`shared_c1_lbc`)。入力 `test/diff_sh3_collections_inputs.rb`、変異 `test/diff_sh3_collections_mutations.rb`。

## #75 の既存テストの変更(範囲が広がったため。検査は弱めていない)
- `test/diff_sh3_inputs.rb` の「範囲外」の入力のうち、範囲内になった6件(`string_literal`・`string_interpolation`・`array_literal`・`array_type`・`string_parameter_type`・`method_call`)を削除し、同じ構文の検査は新しい入力(範囲内の `VALID`、型エラーの `ERRORS`)へ移した(`method_call` の `x.foo()` は C0 が `LUMA-T001` を出すので `t001_method_on_int`)。`first_unsupported_wins` は、配列リテラルが範囲内になったので、コンストラクタ(`Some(1)` が先、`Ok(2)` が後)に替えた。
- `test/diff_sh3_mutations.rb`: 変異 `subset-allows-string-types` を `subset-allows-result-types`(`Option`/`Result` の型を通す誤り)に替え、型検査・コード生成を書き換えたことで文字列が変わった6件の `from` を新しいソースに合わせた(変異の意図・検出する入力は同じ)。`undefined-variable-accepted` の `to` は、型付きの木に合わせた。
- `test/integration/sh3_core_diff_test.rb`: 範囲外の examples の数え方から、この単位で範囲内になった4件を除いた(新しいテストが比べる)。

## 未決・制約(推測しない)
- 型注釈の `Option[T]`・`Result[T, E]`、構造体・列挙型・`case/in`・`try`(#77)、`module`・`require`・Loader(#78)、ジェネリック関数(#79)、`defer`・`do`(#80)、Verifier(#81)、自己コンパイル(#82)は、この単位に含めない。**C1 自身のソースは Host の組込み・`Option`・列挙型・構造体を使うので、C0→C1→C2→C3 はまだできない**。
- `stdlib/*.lm` は全件が `module`/`require`/`case` を使うので、この単位で C0 と一致する入力は無い(全件「未対応」と表示することを差分テストで確かめる)。`examples/` で一致するのは、`strings`・`arrays`・`mir_array`・`mir_string` の4件を #75 の6件に足した10件。
- C1 の `build` は、C0 より遅い(Ruby 製 VM の上)。型付きの木を作るので #75 より少し遅い(小さい入力で約1秒)。

## 影響
- 追加: `compiler/typed.lm`、`test/{diff_sh3_collections_inputs,diff_sh3_collections_mutations}.rb`、`test/integration/sh3_collections_{diff,mutation,docs}_test.rb`、教材 `docs/lessons/sh3-collections.md`、ADR 0093〜0095。
- 変更: `compiler/{ty,bytecode,symbols,subset,resolver,typecheck,codegen,lbc,build,cli}.lm`、`test/{sh3_helpers,diff_sh3_inputs,diff_sh3_mutations}.rb`、`test/integration/sh3_core_diff_test.rb`、`docs/selfhost/status.md`、`README.md`。
