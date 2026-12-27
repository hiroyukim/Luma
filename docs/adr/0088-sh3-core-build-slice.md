# ADR 0088: SH3 の最初の縦スライス: Int/Bool/Unit の `build` を C1(Luma)に移す(Issue #75、暫定)

日付: 2026-12-27 / 状態: 承認済み(2026-12-27、luma-cycleが自動承認。ユーザー委任)。根拠: `docs/spec/self_hosting.md` 3節(決定的な出力)・4節(サブセット)・7節 SH3・8節(検証)、ADR 0065・0068・0076・0079・0081・0086、Issue #75。仕様(`docs/spec/`)は書き換えない。

## 何を作ったか(ADR 0065・0081 の方針どおり)
C1 に `build <file> -o <out.lbc>` を足した。範囲は **Int・Bool・Unit、算術・比較・論理(短絡)、ローカル変数と型推論、代入、if/while、`def`(型注釈つき)、再帰、`main`(Int か Unit)**、式モード(単一の式のプログラム)。工程は C0 の既定経路(AST→バイトコード、ADR 0081)と同じ順序: 字句 → 構文 → [C1 だけ: 範囲の検査] → 名前(Resolver) → 型検査(`main` の検査を含む) → コード生成 → `.lbc` の文字列 → ファイルへ書く。

| C0(Ruby) | C1(Luma、`compiler/`) |
|---|---|
| `Ty`(型の記号)、`Types` | `ty.lm`(`Ty` 列挙型) |
| `Bytecode::Program`・`Instruction`・`Function` | `bytecode.lm`(`BcProgram`・`Instr`・`FnEntry`・`Operand`・`Const`) |
| Resolver の名前の表、TypeChecker の関数署名の表 | `symbols.lm`(`SymbolTable`)・`resolver.lm`(修飾名の呼出しだけ) |
| `TypeChecker`(`statements`・`expressions`)、`Entry.find_main` | `typecheck.lm` |
| `Compiler`(`statements`・`operators`・`slots`) | `codegen.lm` |
| `Bytecode::Serializer.dump` | `lbc.lm`(整形は `json.lm`) |
| `CLI#run_build`・`compile_source` | `cli.lm`(引数・読込み・書出し)・`build.lm`(工程) |
| (C1 だけ) 範囲外の構文を拒否する | `subset.lm` |
| (C1 だけ) `NDef` の形を知る窓口 | `ast_access.lm` |

## 決定(ADR にない判断。すべて暫定)
1. **範囲外は「未対応」と表示して終了コード2。成功を装わない**。文字列・補間・配列・構造体・列挙型・`case`・`try`・`defer`・`do` ブロック・`module`・`require`・`interface`・`impl`・ジェネリック関数・型適用・メソッド・フィールド・添字・組込み関数の呼出し・コンストラクタ(`Some`・`None`・`Ok`・`Err`)・`String`/`Bytes`/`Array`/`Map`/`Option`/`Result` の型・`Result` を返す `main`。表示は1行 `luma: build は C1 では未対応です(FILE:LINE:COL: 構文の名前。この単位の範囲は Int・Bool・Unit だけ)`。範囲の検査(`subset.lm`)は、**字句・構文エラーの後**(診断は C0 と同じ文面で先に出る)、**名前・型検査の前**に、ソースの先頭から順に、最初の範囲外を返す。**既知の帰結**: 範囲内の型エラーと、それより後ろの範囲外の構文が両方ある入力では、C0 は型エラーを出すが C1 は「未対応」を出す(範囲外の入力は C0 と合わせない。差分テストでは範囲外として扱う)。
2. **型付きの木を作らない**。C0 の型検査は `TypedNode` の木を返し、Compiler がそれを読むが、Int・Bool・Unit の範囲では型がコード生成の結果を変えない(命令・オペランドは型で選ばない。`typed.type` を読むのは列挙型・文字列の補間だけ)。C1 の型検査は `Result[Unit, Diagnostic]` を返し、`codegen.lm` は検査済みの AST を直接読む。型付きの木が要るのは、型で命令が変わる範囲(文字列・配列・列挙型)を足す単位(別 Issue)。
3. **診断の順序・文言・Span は C0 と同じ**(最初の診断で止める)。順序: Resolver の T046(修飾名の呼出し。この単位にモジュールが無いので、必ず「未定義のモジュール」)→ コンストラクタ名の関数(T005)→ 全関数の署名(重複・組込み関数・`Map` との衝突 T005、仮引数の型・戻り型の未定義 T002、定義順)→ 各関数の本体(T001〜T009)→ `main`(T012)。コンストラクタ名・組込み関数名の表は `symbols.lm` に写した(C0 の `Generics::PRELUDE`・`Builtins::FUNCTIONS` のキー)。**表を写したので、C0 に組込み関数・コンストラクタが増えたら追従が要る**(変異・差分テストの入力 `t005_builtin_name`・`t005_constructor_name_*` が検出する)。
4. **状態の持ち方**(ADR 0079: 構造体のフィールドは書き換えない): 関数ごとに `TcState`・`CgState` を作り直し、中の `Map`(変数の型・ローカル slot・関数の添字)・`Array`(命令列・定数表・slot の個数・現在の Flow を入れる1要素の配列)を変更する。「代入済みの名前の集合」`Flow` は不変の列挙型(`FlowDead` | `FlowLive(Array[String])`)で、分岐では値を取り出して置き直す(C0 の `@flow`・`dup`・`join`)。`with` は使わない。
5. **C0 の単相化の上限 `Generics::MAX_INSTANCES` を 32 から 128 に上げた**(`lib/luma/typecheck/generics.rb`)。C1 自身(`compiler/main.lm`)が使う `Option[T]`・`Result[T, E]` の具体的な型の数が、SH2 の終了時点で 29、この単位で 32 を超え(`LUMA-T022`)、以後の SH3 の各単位でも増えるため。多相再帰の拒否(宣言が自分を型パラメータそのままでない引数で参照する)と、増え続ける展開を止める上限は残す(上限を超える入力の検査は、無限に増える入力で行っていて、値に依存しない)。ADR 0019 の「総数は32まで」を、この ADR が上書きする。数値の根拠は実測(C1 の SH3 で必要な数の見込み)と余裕で、厳密な値ではない(別の値を決めるなら定数を変えるだけ)。
6. **Verifier は移植しない**(この単位の範囲外。`status.md` の行は未移植のまま)。生成した `.lbc` は、C0 の `exec` が読込み時に Verifier を通す。Issue #75 の「C1 の実行が Ruby 製の Resolver・TypeChecker・Compiler・Verifier を読み込まない検査」は、**C1 の `build` の実行が Ruby 製の Lexer・Parser・Resolver・TypeChecker・Compiler・Loader・AST・HIR・MIR を読み込まない**検査として実装した(`test_c1_build_does_not_load_ruby_compiler_parts`)。`exec` が C1 自身の `.lbc` を読み込むときに、Ruby 製の Verifier・VM・Serializer(読込み側)は必ず読み込まれる(`sh0_exec_parts_test` も同じ。ロードされることを対照として検査する)ので、Issue の文言の「Verifier」は、C1 に Verifier を移植したときの検査と読んだ。移植は SH3 の別の単位。
7. **差分テストの基盤(`test/diff_harness.rb`)は変えない**。C0 の `build` と C1 の `build` を、出力先を一時ディレクトリにして別プロセスで動かし、`[.lbc の内容, stderr, 終了コード]` を返す実行器(`test/sh3_helpers.rb`)を、`DiffHarness.compare` に渡す。入力: `test/diff_sh3_inputs.rb`(範囲内39件、診断42件、範囲外22件、`examples/` と `bench/` のうち範囲内の8件)。変異: `test/diff_sh3_mutations.rb`(39件。Ruby の `Mutation#apply` を使う)。
8. **`NDef` を読むのは `ast_access.lm` だけ**。Parser が `NDef` に項目を足すとき(型パラメータ境界 `[T: Iface]`、#73・ADR 0085 など)に、直す場所を1か所にするため。他のファイルは `DefView` を使う(`compiler/parser.lm`・`ast.lm`・`ast_print.lm` は、この Issue では変えていない)。

## 未決・制約(推測しない)
- 範囲外の構文(文字列・配列・構造体・列挙型・`case`・`defer`・ジェネリクス・モジュール・`require` など)。`examples/` のうち範囲内は 8 件で、残りは「未対応」。**C1 の自己コンパイル(C0→C1→C2→C3)は、この単位ではできない**(C1 のソース自身が範囲外の構文を使う)。
- Verifier の移植。HIR/MIR/SSA(SH4)。型パラメータ境界 `[T: Iface]`(#73。C1 の Parser が拒否する)。
- C1 の `build` は、C0 より遅い(Ruby 製 VM の上で動く)。小さな入力で 1〜1.5 秒(主に C1 の `.lbc` の読込みと検証)。
- 書出しの失敗の文言(ADR 0092)、`.lbc` の空の配列の書式(ADR 0091)。

## 影響
- 追加: `compiler/{ty,bytecode,symbols,ast_access,subset,resolver,typecheck,codegen,lbc,build,strutil}.lm`、`test/{sh3_helpers,diff_sh3_inputs,diff_sh3_mutations}.rb`、`test/integration/sh3_core_{diff,mutation,docs}_test.rb`、教材 `docs/lessons/sh3-core.md`。
- 変更: `compiler/cli.lm`(`build` を実装)、`lib/luma/typecheck/generics.rb`(上限)、`lib/luma/bytecode/serializer.rb`(ADR 0091)、`lib/luma/cli/lbc_commands.rb`(ADR 0092)、`docs/selfhost/status.md`、`README.md`。
