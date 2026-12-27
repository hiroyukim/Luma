# ADR 0098: Verifier の差分テスト・変異テストの作り方と所要時間(Issue #81、暫定)

日付: 2026-12-27 / 状態: 承認済み(2026-12-27、luma-cycleが自動承認。ユーザー委任)。根拠: `docs/spec/self_hosting.md` 8節(差分テスト・変異テスト)、ADR 0076・0090(所要時間)・0096・0097、CLAUDE.md 第4節。ADR 0090 は変えない。

## 決定
1. **入力は、C0 の Verifier のテスト(`test/unit/verifier_test.rb`・`verifier_structure_m4_test.rb`・`verifier_helpers.rb`)と同じ手書きバイトコード**(`Luma::Bytecode::Program` を Ruby で組み、`Serializer.dump` で `.lbc` にする)。C0 の `dump` は検証しないので、不正なバイトコードも書き出せる。JSON の形の不正(B002〜B004)は、合格するプログラムの JSON を壊して作る。`test/diff_sh3_verify_inputs.rb`(合格12・構造31・流れ24・位置5・読込み30・JSON でない8・範囲外7。計117件)。期待する code は手で固定(C0 の出力をなぞらない)。
2. **比較は `DiffHarness.compare`**(基盤は変えない。`Runners.c0`・`Runners.c1` に形態 `["verify"]` を渡す)。C0 の `build` が作った .lbc のうち範囲内(39件+`examples/`・`bench/` の8件)は全件、C1 の Verifier が受理することを検査する。範囲外の `examples/` は、3件に1件を見本にして「未対応」を確かめる(C1 の起動が約1秒かかるため)。
3. **変異は2種類**(`test/diff_sh3_verify_mutations.rb`): (a) C1(`compiler/{verify,lbc_read,jread,rbinspect,cli}.lm`)をわざと壊す39件。壊した C1 と C0 を、手がかりの入力で比べ、不一致が出ること。(b) C0 の Verifier(`lib/luma/bytecode/verifier/*.rb`)をわざと緩める10件。**lib と bin のコピー**に入れた緩い C0 と、変えていない C1 を比べ、不一致が出ること(元のファイルは変えない)。検出の定義は ADR 0076 と同じ(変異前に全件一致、変異後に不一致。未対応・読込み失敗は検出としない)。手がかりの入力は変異ごとに名前で固定する(全入力で走らせない)。
4. **コード生成の変異**(Issue #81 の「C1 のコード生成にわざと誤りを入れる」)は、#75 の変異39件(`sh3_core_mutation_test`)が引き続き全件検出する。C1 の build が検証を通すようになったので、コード生成の誤りは、バイト列の不一致に加えて `LUMA-V0xx` でも拒否される(`test_c1_build_verifies_before_writing_the_lbc` が、HALT を落とす変異で確かめる)。
5. **所要時間**: C1 の起動は、自分の `.lbc`(約3.5MB)の読込みと検証で、1回 約1秒(Ruby 製 VM の上)。新しいテストの時間は docs/test-time.md の方法で計測し、`docs/lessons/sh3-verifier.md` に書く。重い比較は、既存の並列化・スロット(ADR 0090)に乗せ、C0 の結果の共有(`Runners.memoize`)を使う。`test/diff_harness.rb` は変えない。

## 未決・制約
- 範囲外の命令の差分テストは、その命令を扱う単位(#77〜#80)で足す。
- C0 の json の版による差(最も内側が空の配列の入れ子)は、C0 自身の挙動の差で、入力を避けた(ADR 0097 決定4)。
