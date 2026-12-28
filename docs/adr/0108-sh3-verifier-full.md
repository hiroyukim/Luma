# ADR 0108: SH3 の Verifier を全部移す: 命令66個・全部の表・型、build は常に検証する(Issue #81、暫定)

日付: 2026-12-29 / 状態: 承認済み(2026-12-29、luma-cycleが自動承認。ユーザー委任)。根拠: `docs/spec/self_hosting.md` 4節(サブセットと全機能の区別)・7節 SH3・8節(検証)、ADR 0004・0011・0017・0018・0019・0020・0021・0054・0059・0062(C0 の Verifier の各規則)、ADR 0076・0079・0096・0097・0098・0100・0105、Issue #81、CLAUDE.md 第6節(バイトコードは実行前に検証する)。仕様(`docs/spec/`)は書き換えない。**C0 の公開挙動は変えない**(C0 の Ruby コードは1行も変えない)。

## 何を作ったか
ADR 0096 が Int・Bool・Unit の命令21個で止めた C1 の Verifier を、C0 の `Bytecode::Verifier` と同じ範囲に広げた。

| 追加した範囲 | C0(Ruby) | C1(Luma、`compiler/`) |
|---|---|---|
| 残りの命令45個(文字列・Bytes・構造体・列挙型・配列・Map・fd・Host・資源・defer・ブロック・`RETURN_UNWIND`) | `verifier/{text,struct,enum,array,map,bytes,fd,block}_effects.rb`・`value_effects.rb`・`operands.rb` | `verify.lm`(`Luma::Verify`)、命令の表は `verify_ops.lm`(命令66個) |
| 構造体表・列挙型表・配列型表・Map型表・ブロック型表 | `verifier/{struct,enum,array,map,block}_table.rb`(V013・V015・V014・V017) | `verify.lm`(`check_tables`)、読込みは `lbc_read.lm`(`decode_tables`)、表の入れ物は `vprog.lm`(`VStruct`・`VEnum`・`VVariant`) |
| defer・ブロックの領域、ブロック本体の `STORE_LOCAL` | `verifier/defer_table.rb`・`block_table.rb`・`block_stores.rb`(V016・V017・V018) | `verify.lm`(`check_defer_regions`・`check_block_regions`・`check_block_store`) |
| 型 `String`・`Bytes`・`Array[…]`・`Map[…]`・`Fn[…]`、文字列の定数 | `lib/luma/types.rb` | 型は**名前の文字列**で持つ(C0 は Symbol)。名前の組み立て・分解は `vtypes.lm`(`Luma::VTypes`)。文字列の定数は `ConstStr` |

## 決定(ADR にない判断。すべて暫定)
1. **「未対応」の経路をすべて無くした**。ADR 0096 決定2(範囲外は「未対応」と表示して終了コード2)で置き換える。`VProg` の `unsupported` 欄、`Luma::Verify.unsupported_reason`、`VerifyUnsupported`、`is_out_of_range` は削除した。C1 の `verify` は、読込めた `.lbc` のすべてを C0 と同じ診断(code・位置・メッセージ・検査の順序・終了コード)で受理または拒否する。
2. **C1 の `build` は、`.lbc` を書く前に、すべての命令・表を検証する**。**ADR 0100 決定5(範囲外の命令・表を含むプログラムは、検証せずに書き出す)をこの決定で置き換える**。範囲が揃ったので、もう要らない。検証が通らなければ診断を出し、`.lbc` を作らず、終了コード2(C0 の `build` は検証しないので、**C0 は変えない**)。コード生成が正しければ、`.lbc` は C0 とバイト一致のまま。コード生成の誤りは、バイト列の不一致に加えて `LUMA-V0xx` でも拒否される(`sh3_verify_full_diff_test.rb` の `BUILD_MUTATIONS`)。
3. **暫定判断**(ユーザーの確認を待つ): (a) 型の名前の組み立て・分解(`Array[…]`・`Map[K,V]`・`Fn[…]`。括弧の深さを数えて引数を分ける)は、C0 の `lib/luma/types.rb` の規則を、バイトの操作で写した。`Std::Regexp` は使わない(ADR 0079)。(b) ブロック本体の `STORE_LOCAL`(V018)の検査は、C0 の `BlockStores` と同じ順序(本体を囲む `MAKE_BLOCK` を内側から外側へ、型が決まっている slot の型の一致を先、次に、未初期化の slot の書込みの型の一致)で、流れ検査の作業場(`FlowCtx`)に持つ。(c) 診断に埋める型は、Ruby の Symbol の `inspect`(`:Int`・`:"Array[Int]"`)と同じ表記にそろえた(`rbinspect.lm` の `symbol`・`symbols`)。
4. **状態の持ち方**(ADR 0079、ADR 0096 決定5と同じ): `FState` は不変で、命令ごとに作り直す。流れ検査の作業場 `FlowCtx`(命令ごとの状態、`STORE_LOCAL` の型の表 `Map[Int, Array[String]]`、ブロック本体が書いた slot の列)は、変更して持つ配列・Map の入れ物。
5. **差分テストと変異テスト**: 手書きの不正な `.lbc` 506件(全命令66個・V001〜V018・B002〜B004)と、第1段の117件(範囲外だった7件を含む)を、C0 と C1 の `verify` で比べて全件一致。C0 が出す `.lbc`(単体の例・examples)を全件 C1 が受理。変異: C1 を壊す変異と、C0 の Verifier を緩める変異(`test/diff_sh3_verify_full_mutations.rb`)を全件検出。C0 の検証は、入力が多いので同じプロセスで動かす(別プロセスの C0 との一致は見本で確かめる)。

## 残る差(推測しない・隠さない)
- B001(JSON として読めない)の後ろの文言、JSON のコメント・単独のサロゲートの扱い、Ruby の `inspect` が未割当の符号位置を `\u{…}` と出す件は、ADR 0097 のとおり C0 と違う(診断の code と終了コードは同じ)。
- C1 自身の `.lbc` を実行する `luma exec` は C0 の Ruby 製 Verifier を通る(実行基盤。ADR 0096 決定6)。C1 の `verify`・`build` の**判定**が Ruby 製の Verifier を使わないことだけを検査する。
- `LUMA-V006`(Span の不整合)は、`.lbc` の Span が命令から作られるので、`.lbc` 経由では起こらない。構造体表・列挙型表の「形が壊れた」V013・V015 も、読込みが形を保証するので、`.lbc` 経由では起こらない(B004 になる)。

## 影響
- 追加: `compiler/vtypes.lm`、`test/{diff_sh3_verify_full_inputs,diff_sh3_verify_full_mutations}.rb`、`test/integration/sh3_verify_full_{diff,mutation}_test.rb`。
- 変更: `compiler/{vprog,verify_ops,verify,lbc_read,build,cli}.lm`、`test/diff_sh3_verify_{inputs,mutations}.rb`、`test/integration/sh3_verify_{diff,mutation,docs}_test.rb`、ADR 0096・0100 に「ADR 0108 で置き換え」の注記、`docs/selfhost/status.md`・`docs/lessons/sh3-verifier.md`・`README.md`・`compiler/README.md`。
