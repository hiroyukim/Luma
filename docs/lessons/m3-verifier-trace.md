# M3: Verifierとtrace

## 解決する問題
バイトコードをそのまま実行すると、手書き・破損した列でスタックが壊れる。実行前に不変条件を静的に確かめる(検証)。実行中の値スタックの遷移は `--trace` で観察する。

## Verifierの不変条件(`Luma::Bytecode::Verifier`)
1. 全opcodeが既知(V001)。
2. `CONST` のオペランドは定数表の範囲内、他の命令にオペランドは無い(V002)。
3. 各命令の実行前に、必要な個数の値がスタックにある(V003)。
4. HALT時にスタックは1個(V004)。
5. HALTが末尾に1つだけある(V005)。
直線コードなので、命令ごとにスタック高を足し引きするだけで検証できる。分岐・ローカルはM4。

## 意図的な不正例
`CONST 0; ADD; HALT`(定数表 `[1]`)は、ADDが2個必要なのに1個しかなく `LUMA-V003`。`CONST 5; HALT` は定数表の範囲外で `LUMA-V002`。テストは `test/unit/verifier_test.rb`。

## traceの読み方
```sh
ruby -Ilib bin/luma run --trace examples/arithmetic.lm
```
stderrに次のような行が出る(stdoutは `7` のまま)。
```
0002 CONST 2    => [1, 2, 3]
0003 MUL        => [1, 6]
0004 ADD        => [7]
```
左から命令番号、実行した命令、実行後の値スタック(右が先頭)。後置順なので `2*3` が先に畳まれる。trapした場合は最後に `trap LUMA-R001: ...`。

## 実装の対応
Verifier: `lib/luma/bytecode/verifier.rb`。VMは `run` の先頭で必ず検証する。trapや診断の一覧は `docs/diagnostics.md`、暫定判断は ADR 0004。

## 制約
traceの書式は暫定。検証は直線コードのみ。
