# M7: do ブロックと最小閉包

## 解決する問題と理論用語
「呼び出す側が、処理の一部を呼ばれる側へ渡したい」。繰り返し(`each`・`times`)や後始末のように、**手続きを引数に渡す**場面がある。Luma は `f(args) do |x| ... end` の形でこれを書く。渡される手続きを**ブロック**、ブロックが外側の変数を読み書きできる仕組みを**閉包**(クロージャ)という。仕様の根拠は設計書3.1・3.3・3.6、12節 M7。決めた細部は ADR 0021(暫定)。

- **第2級の関数**: Luma のブロックは、引数として渡して呼ぶことしかできない(変数に保存する・返す・配列に入れることはできない)。そのため、ブロックを作った関数のフレームは、ブロックが動いている間かならず生きている。これが閉包の実装を小さくできる理由。
- **捕捉(capture)**: ブロックが外側のローカルを使うこと。Luma は**作ったフレームのローカルをそのまま共有**する(値のコピーではない)ので、`total = total + i` のような累積が書ける。
- **非局所return**: ブロックの中の `return` が、ブロックではなく外側の関数から抜ける仕組み。Ruby にはあるが、Luma は導入しない(ブロックの中の `return` は拒否)。`try` も同様に拒否する。

## 小さい入力例と変換前後
```ruby
def times(n: Int, block: (Int) -> Unit): Unit   # 末尾の仮引数が関数型 = ブロックを受ける
  i = 0
  while i < n
    block(i)                                     # ブロックを呼ぶ
    i = i + 1
  end
end

def main: Int
  total = 0
  times(4) do |i|                                # 呼出し側の引数は1つ少ない
    total = total + i                            # 外側の total を更新する。末尾の式が値(ここは Unit)
  end
  total                                          # 6
end
```
`luma build` → `luma disasm` では、`main` の `times(4) do |i| ... end` が次の形になる(番号は例)。
```
CONST 3                ; 4
MAKE_BLOCK 52,0        ; 閉包を積み、本体を飛ばして 52+1 へ進む。0 はブロック型表(Fn[Int,Unit])の添字
STORE_LOCAL 5          ; 本体: 引数 i を受ける
LOAD_LOCAL 4 ...       ; total = total + i
BLOCK_END              ; 本体の終わり(値は値スタックの先頭)
CALL 0,2               ; times(4, <block>)
```
`times` の中の `block(i)` は `CALL_BLOCK 1,1`(ローカル1の閉包を、引数1個で呼ぶ)になる。

## 理論がどのクラス・メソッド・データ構造に対応するか
| 概念 | 場所 |
|---|---|
| 構文 `do \|x\| ... end`、関数型 `(Int) -> Int` | `Parser::Blocks#parse_trailing_block`、`Parser::Definitions#parse_function_type`、`AST::DoBlock`・`AST::FuncTypeRef`(`lib/luma/ast/blocks.rb`) |
| 関数型の記号 `Fn[Int,Int]` | `Types.function_of`・`function_params`・`function_return`(`lib/luma/types.rb`) |
| 第2級の制限(T043・T044)、スコープ、ブロックの値 | `TypeChecker::Blocks`(`lib/luma/typecheck/blocks.rb`) |
| return・try・defer の拒否(T042・T020・T041) | `Statements#check_return`、`Try#check_try`、`Defer#check_defer` と `@in_block` |
| 閉包の生成と呼出し | VM: `MAKE_BLOCK`・`CALL_BLOCK`・`BLOCK_END`(`VM::Blocks`、`Closure` = 本体の入口 + 作ったフレーム)。評価器: `Evaluator::Blocks`(`BlockClosure` = ブロックのAST + 環境) |
| `items.each do ... end` | 型検査 `check_each`、コード生成 `Compiler::Blocks#emit_each`(`ARRAY_LEN` の反復)、評価器 `eval_each` |
| 実行前の検証 | `Verifier::BlockTable`(構造、V017)、`Verifier::Flow#block_successors`・`check_block_end`(スタックと型)、`BlockEffects`(`CALL_BLOCK` の型) |
| `.lbc` | ブロック型表 `block_types`(`Serializer::Tables`) |

要点: ブロックの本体は、それを書いた関数の命令列の途中に置く(deferと同じ)。ローカルのslotをそのまま使うので、別の関数にするよりslotの対応表が要らない。呼ぶと新しいフレームを積むが、`locals` は作ったフレームのものを共有する。

## 実行コマンド、期待結果、意図的な失敗例
```sh
ruby -Ilib bin/luma run examples/blocks.lm            # 146
ruby -Ilib bin/luma run examples/blocks.lm --trace    # CALL_BLOCK と BLOCK_END で、フレームの深さ(depth)が増減する
ruby -Ilib bin/luma ast examples/blocks.lm --json     # DoBlock・BlockParam・FuncTypeRef の木
ruby -Ilib bin/luma build examples/blocks.lm -o /tmp/blocks.lbc && ruby -Ilib bin/luma disasm /tmp/blocks.lbc
```
意図的な失敗(すべて終了コード2):
```ruby
def f: Int
  times(1) do |i|
    return 1            # error[LUMA-T042]: 'return' is not allowed in a do block
  end
  0
end
```
- `y = try(r)` をブロックの中に書く → `LUMA-T020`。ブロックの中の `defer` → `LUMA-T041`。
- 関数型を末尾の仮引数以外に書く、ブロック引数 `block` を `v = block` のように値として使う → `LUMA-T043`。
- ブロックを取らない関数に `do ... end` を渡す、取る関数をブロックなしで呼ぶ → `LUMA-T044`。
- `do |a, b|` の個数が関数型と合わない → `LUMA-T009`。ブロックの引数が外側の同名ローカルを隠す → 警告 `LUMA-W003`(実行は続く)。
- 偽造した `.lbc` で `BLOCK_END` を `RETURN` に書き換える → `luma exec` が `LUMA-V017`(または V002)で拒否する。

## 実装の制約と、次に発展させる点
- ブロックは値として保存・返却できない(第2級)。保存を許すなら、フレームの寿命を超えて生きる環境(ヒープ上の閉包)と、GCのルート(閉包が持つローカル)が必要になる。
- ジェネリックな関数がないので、`map` などは `Int` 専用の関数を書く。型パラメータ付きの `def` と単相化(列挙型の仕組みの拡張)が次の段階。
- ブロックの値の型は、関数型の戻り型と完全一致(`each` は `Unit`)。値を捨てる緩い規則や、複数のブロック引数は未対応。
- 標準ライブラリ(`Std::IO` など)の高階関数は、この仕組みの上に作る。
