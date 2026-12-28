# ADR 0096: SH3 の Verifier を Luma に移す: `verify` の入口・範囲・build での検証(Issue #81、暫定)

日付: 2026-12-27 / 状態: 承認済み(2026-12-27、luma-cycleが自動承認。ユーザー委任)。根拠: `docs/spec/self_hosting.md` 3節(決定的な出力)・4節(サブセット)・7節 SH3・8節(検証)、ADR 0004・0011(Verifier)、ADR 0015(`.lbc`)、ADR 0065・0076・0079・0081・0088・0092、Issue #81、CLAUDE.md 第6節(バイトコードは実行前に検証する。Ruby Marshal を読まない)。仕様(`docs/spec/`)は書き換えない。

## 何を作ったか
C0 の `Bytecode::Verifier`(構造検査 `Structure`・流れ検査 `Flow`)を、C1 が出せる/扱える命令(Int・Bool・Unit。ADR 0088 と同じ範囲)について、Luma に移した。完全な検証(文字列・構造体・配列・列挙型・Map・Bytes・fd・Host・defer・ブロック)は #77〜#80 が命令を足した後に広げる。

| C0(Ruby) | C1(Luma、`compiler/`) |
|---|---|
| `Bytecode::Program`・`Instruction`・`Function`(検証の入力) | `vprog.lm`(`VProg`・`VInstr`・`VFn`。`.lbc` 由来と C1 の `BcProgram` 由来の両方をこの形にする) |
| `Verifier`・`Structure`・`Flow`・`Effects`・`Operands`・`FunctionTable`・`ValueEffects` | `verify.lm`(`Luma::Verify`)、命令の表は `verify_ops.lm` |
| `Serializer::Decoder`(`.lbc` の読込み。B001〜B004) | `lbc_read.lm`(読込み)、`jread.lm`(JSON の読込み。C0 は標準の `JSON.parse`)、`rbinspect.lm`(診断に埋める値の Ruby `inspect`) |
| `CLI#run_verify`(新設) | `cli.lm` の `run_verify` |

## 決定(ADR にない判断。すべて暫定)
1. **`luma verify <program.lbc>` を C0 と C1 の両方に足した**(C0: `lib/luma/cli/lbc_commands.rb` の `run_verify`、USAGE に1行)。読込み(`Serializer.decode`)と Verifier だけを行い、**実行しない**。合格は stdout に1行 `ok: verified N instructions, M functions`・終了コード0。不合格は `exec` と同じ診断(埋め込みソースがあれば `PATH:行:列: error[CODE]: …`、無ければ位置なし)を stderr へ・終了コード2。stdout は空。引数は `exec`・`disasm` と同じ(`.lbc` がちょうど1つ。読めなければ `luma: cannot read PATH: 理由`、2)。理由: Issue #81 が「C1 の `verify` 相当の入口」を求め、不正な .lbc の結果(code・メッセージ・終了コード)を C0 と比べる対象が要る。C0 の既存の入口(`exec`)は合格すると実行してしまい、`disasm` は逆アセンブルを出すので、比べるための検証だけの入口にした。C0 の公開 CLI が1つ増える(教材用。ユーザー承認待ち)。
2. **(ADR 0108 で置き換え。この決定は第1段の記録として残す)** **範囲外は「未対応」と表示して終了コード2。成功を装わない**(ADR 0088 決定1と同じ扱い)。範囲外は、(a) 空でない構造体表・配列型表・Map型表・列挙型表・ブロック型表、(b) 文字列の定数、(c) 範囲外の命令(C0 の `SHAPES` のうち、Int・Bool・Unit の命令21個以外の45個。名前は `verify_ops.lm` に写し、test が C0 の `SHAPES` と同じ集合であることを検査する)、(d) 関数の署名の範囲外の型(`String`・`Bytes`・`Array[…]`・`Map[…]`・末尾の引数の `Fn[…]`)。判定は、読込みが通った後(B001〜B004 が先)、構造検査の前に、(a)〜(d) の順で最初の1つ。**既知の帰結**: 範囲外の要素と範囲内の違反が両方ある .lbc は、C0 は違反の診断を出し、C1 は未対応を出す(差分テストでは範囲外として扱い、一致を求めない)。未知の opcode(C0 の `SHAPES` にも無い名前)は範囲外ではなく、C0 と同じ `LUMA-V001`。
3. **C1 の `build` は、`.lbc` の文字列を作る前に、C1 の Verifier で自分のバイトコードを検証する**(`build.lm` の `emit_text`)。通らなければ診断(`LUMA-V0xx`、位置はソースの Span)を出し、`.lbc` を作らず、終了コード2。C0 の `build` は検証しない(`exec`・`verify` が読込み時に検証する)ので、**C0 は変えない**。コード生成が正しければ、この検証は何も変えない(`.lbc` は C0 とバイト一致のまま)。コード生成の誤りは、差分テスト(バイト列の不一致)に加えて、`LUMA-V0xx` でも拒否される(`test_c1_build_verifies_before_writing_the_lbc`)。
4. **診断の code・位置(Span)・メッセージ・検査の順序は C0 と同じ**。順序: 空(V005)→ 関数表(V011)→ 領域ごとに、命令を前から(V001・V002・V007・V010・V011・V005)→ 入口コードの終端(V005)→ 領域ごとの流れ検査(V003・V004・V005・V008・V009・V012)。最初の違反だけを報告する。流れ検査は C0 と同じ前向きデータフロー(小さい命令番号から、合流でスタックの型の列の一致を要求し、ローカルは共通部分)。診断に埋める値は Ruby の `inspect` と同じ表記(`nil`・`[1, 2]`・`:Int`・`:"Array[Int]"`・関数名の `"f\"x"`)。
5. **状態の持ち方**(ADR 0079: フィールドは書き換えない): `FState`(スタックの型の列とローカルの型の列)は不変の値で、命令ごとに作り直す(C0 の `dup`)。命令ごとの状態は `Array[Option[FState]]`、待ち行列は `Array[Int]` を変更して持つ。
6. **「C1 の実行が Ruby 製の Verifier を読み込まない」検査は、ADR 0088 決定6と同じ読み方**。C1 自身の `.lbc` を C0 の `exec` が読み込むとき、Ruby 製の Verifier は必ず読み込まれる(実行基盤)。C1 の `verify`・`build` の**判定**が Ruby 製の Verifier を使わないことは、差分テストと、C0 の Verifier だけを緩めた変異(緩めた C0 と元の C1 が不一致になる)で確かめる。読み込まれる Ruby 製部品の検査(Lexer・Parser・Resolver・TypeChecker・Compiler・Loader・AST・HIR・MIR を読み込まない)は `verify` にも足した。
7. **型の分類は近似**: 関数の署名の型を、0(`Int`・`Bool`・`Unit`)・1(C0 が知るが範囲外)・2(未知)に分ける。`Array[…]`・`Map[…]`・`Fn[…]` は、中身を検査せず1にする。C0 は中身が未知なら `LUMA-V011` にするが、C1 は未対応と表示する(範囲外の入力は C0 と合わせない)。

## 未決・制約(推測しない)
- 範囲外の命令・表・型の検証(#77〜#80)。HIR/MIR/SSA の Verifier(SH4)。
- 埋め込みソースの本文の外を指す Span を持つ .lbc: C0 の `Source#location` は `ArgumentError` で落ちる(実装バグ相当)。C1 は位置なしで code とメッセージを出し、終了コード2。差分テストの対象にしない。
- `verify` の成功時の1行の文言は、教材用の暫定。

## 影響
- 追加: `compiler/{vprog,jread,rbinspect,lbc_read,verify_ops,verify}.lm`、`test/{diff_sh3_verify_inputs,diff_sh3_verify_mutations}.rb`、`test/integration/sh3_verify_{diff,mutation,docs}_test.rb`、教材 `docs/lessons/sh3-verifier.md`。
- 変更: `compiler/{cli,build}.lm`(`verify`、build での検証、USAGE)、`lib/luma/cli.rb`・`lib/luma/cli/lbc_commands.rb`(`verify`)、`docs/selfhost/status.md`・`README.md`・`compiler/README.md`。
