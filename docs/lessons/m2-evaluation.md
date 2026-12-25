# M2: 参照評価器・コード生成・VM

## 解決する問題と用語
同じASTを2通りに実行し、結果が一致することで実装を検証する。**参照評価器**はASTを直接歩く基準実装、**VM**はASTから生成した**バイトコード**をスタックで実行する。両者の違いは**trap**(利用者プログラムの実行時失敗)でも一致させる。

## 小さい入力例
`1 + 2 * 3`(AST: `Add(Int(1), Mul(Int(2), Int(3)))`)

```text
CONST 0   [1]
CONST 1   [1, 2]
CONST 2   [1, 2, 3]
MUL       [1, 6]
ADD       [7]
HALT      最終値 7
```

後置順に出力するので、左オペランド→右オペランド→演算の順になり、評価順は左から右になる。

## 対応するコード
- `Luma::Evaluator`(lib/luma/evaluator.rb): 参照評価器
- `Luma::Compiler`(lib/luma/compiler.rb): AST→`Bytecode::Program`(命令・定数表・命令ごとのSpan表)
- `Luma::VM`(lib/luma/vm.rb): 値スタックの遷移を、`VM.new(record_history: true)` のときだけ `ExecutionResult#stack_history` に残す(ADR 0053)
- `Luma::IntMath`: 除算・剰余の意味を一箇所に集約

## 除算の意味
Rubyの `-7 / 3` は `-3`(床方向)だが、Lumaは0方向への切り捨てで `-2`。剰余は `a == (a/b)*b + a%b` を満たすので `-7 % 3 == -1`。Rubyの `/` `%` は使わない。

## 実行と失敗例
```sh
ruby -Ilib bin/luma run examples/arithmetic.lm   # 7
echo '1 + 4 / 0' > /tmp/zero.lm
ruby -Ilib bin/luma run /tmp/zero.lm             # stderr: zero.lm:1:5: error[LUMA-R001]: division by zero (/)、終了コード1
```
trap(終了コード1)・コンパイルエラー(2)・Rubyの例外(実装バグ)は別物として扱う。

## 制約と次の段階
Verifierと `--trace` はM3。変数・関数・分岐はM4。codeと表示は #6 の決定待ち(ADR 0003)。
