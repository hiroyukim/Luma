# M4: ローカル・分岐・関数呼出しのコード生成とVM

## 解く問題
式だけの言語(M2)から、ローカル変数、`if`/`while`、関数呼出しと再帰を持つ言語へ進む。ASTの形(入れ子)と、VMの形(平らな命令列・値スタック・呼出しフレーム)の対応を観察できるようにする。

## 小さい入力と変換
`examples/functions.lm`(抜粋)。

```
def square(x: Int): Int
  x * x
end
def main: Int
  a = square(3)
  a
end
```

バイトコード(命令番号: 命令)。入口の `CALL main; HALT` の後ろに、関数が定義順に並ぶ。

```
0 CALL 1,0        # 入口: main(関数表の1番)を呼ぶ
1 HALT
2 LOAD_LOCAL 0    # square: x を積む
3 LOAD_LOCAL 0
4 MUL
5 RETURN
6 CONST 0         # main: 3
7 CALL 0,1        # square(3)
8 STORE_LOCAL 0   # a =
9 LOAD_LOCAL 0
10 RETURN
```

`luma run --trace examples/functions.lm` は、実行した命令ごとに、実行後の値スタック、実行したフレームと深さを stderr へ出す。

```
0000 CALL 1,0   => []  @<entry> depth=1 -> main
0006 CONST 0    => [3]  @main depth=1
0007 CALL 0,1   => []  @main depth=2 -> square
0002 LOAD_LOCAL 0 => [3]  @square depth=2
0004 MUL        => [9]  @square depth=2
0005 RETURN     => [9]  @square depth=1
```

`CALL` は引数を値スタックから取り、新しいフレームのローカル(slot 0 から)へ移し、戻り先(次の命令番号)を保存する。`RETURN` は戻り値をスタックに残して戻り先へ進む。

## 理論用語と実装の対応
- コード生成(後置順): `Compiler`(`compiler.rb`、文は `compiler/statements.rb`)。左→右の評価順と短絡(`JUMP_IF_FALSE` と `JUMP`)。
- 呼出しフレーム・戻り先: `VM::Frame`(関数、ローカル、戻り先)。再帰の深さ上限 `MAX_CALL_DEPTH` 超過は `LUMA-R002`。
- 検証(データフロー解析): `Bytecode::Verifier`。`Structure` が分岐先・オペランド・関数表、`Flow` が合流の高さと型、ローカルの確実な初期化、CALLの引数、RETURNの値を検査する。
- 参照評価器: `Evaluator`。VMと同じ値・trap・Spanを返すことで、コード生成とVMの誤りを検出する(差分テスト)。

## 実行と期待結果
```sh
ruby --disable-gems -Ilib bin/luma run examples/functions.lm          # 9(mainの戻り値。OS終了コードは0)
ruby --disable-gems -Ilib bin/luma run --trace examples/functions.lm  # 上のtrace(stderr)
```
意図的な失敗例:
- `def main: Int ⏎ 1 / 0 ⏎ end` → `LUMA-R001`、終了コード1(位置は `1 / 0`)。
- `def f(n: Int): Int ⏎ f(n + 1) ⏎ end` と `main` から `f(0)` → `LUMA-R002`(位置は再帰の呼出し式)、終了コード1。
- `main` が無い、または `def main: Bool` → `LUMA-T012`、終了コード2。
- 不正なバイトコード(範囲外の `JUMP` など)は `Verifier` が `LUMA-V007` などで拒否する(`test/unit/verifier_*_m4_test.rb`)。

## 制約と発展
- 再帰の深さ上限1000は暫定値(ADR 0008・0011)。参照評価器は呼出しごとにFiberを使い、Rubyの1本のスタック上限(約9000フレーム)に縛られないようにしている。
- VMに命令数の燃料は無い。`while true` は終了しない。
- 次: 最適化(M8のHIR/MIR/SSA)、`.lbc` 形式(M7)、文字列・配列(M5)。
