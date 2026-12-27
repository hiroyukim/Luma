# 教材: SH3 の第4の縦スライス(defer と do ブロックのコンパイルを Luma で書く、Issue #80、ADR 0101)

## 解決する問題と理論用語
#77 までの C1 は、関数の本体を前から後ろへ実行するだけの `build` だった。この単位は、**関数の終了時に必ず実行する処理(defer)**と、**呼出し側のローカルを読み書きする小さな無名関数(do ブロック)**を足す。

- **defer**: `defer do ... end` は、その場では本体を実行せず「終了時の処理」として登録する。関数が `return`・`try` の早期リターン・trap のどれで終わっても、登録と逆の順(LIFO)に実行される。バイトコードでは `DEFER 終端 … DEFER_END`。実行順は VM の仕事で、コンパイラは本体を命令列の途中に置き、飛ばすだけ。
- **最小閉包**: do ブロックは、書いた関数のローカルを(登録時でなく)実行時に読み書きできる。`MAKE_BLOCK` が「本体の入口と、いまのフレーム」を値(閉包)として積み、受ける関数が `block(x)`(`CALL_BLOCK`)で呼ぶ。本体のローカルは、外側のフレームの slot をそのまま使う。
- **第2級**: 関数型 `(Int) -> Unit` は、関数の**末尾の仮引数の型**にだけ書ける。変数・戻り値・フィールドにはできず(T043)、呼出し `block(x)` にしか使えない。非局所 return はない(T042・T020)。
- **文脈の管理**: 型検査は「いま do ブロックの中か・defer の本体の中か」を持ち、`return`・`try`・入れ子の defer を禁止する。本体を検査し終えたら、本体の中で作った名前と代入済みの状態を捨てる(外側のローカルへの代入は型だけが残る。#50 の不変条件)。
- **差分テスト・変異テスト**: C0 と C1 の `.lbc`・診断・終了コードを比べ、C1 にわざと誤りを入れて(77件)全件検出する(spec 8節)。

## 小さい入力例と変換前後
```
def work(acc: Array[Int]): Int
  defer do
    acc.push(1)
  end
  acc.push(0)
  7
end
```
`luma disasm` で見ると、`DEFER 7`(登録して、DEFER_END の位置 7 へ飛ぶ)→ `LOAD_LOCAL 0`・`CONST`・`ARRAY_PUSH`(本体)→ `POP`(本体の値を捨てる)→ `DEFER_END` → `CONST unit`(式としての defer は Unit)、の順になる。その後ろが `acc.push(0)` と `7`。実行すると、`RETURN` の前に登録済みの本体が走り、`acc` は `[0, 1]` になる。

```
def times(n: Int, block: (Int) -> Unit): Unit
  ...
    block(i)
end
def main: Int
  total = 0
  times(4) do |i|
    total = total + i
  end
  total
end
```
`main` の呼出しは、`CONST 4` → `MAKE_BLOCK [終端, 0]`(ブロック型表の 0 番 `Fn[Int,Unit]`)→ `STORE_LOCAL`(引数 `i`)→ 本体 → `BLOCK_END` → `CALL times, 2`(明示の引数1個+閉包)。`times` の中の `block(i)` は `CALL_BLOCK [slot, 1]`。

## どのクラス・メソッド・データ構造に対応するか
| 理論 | C1 | C0 |
|---|---|---|
| 関数型 `Fn[...]` | `ty.lm` の `TyFn`・`resolve_block_type`・`type_text`(T043 の文言) | `types.rb` の `function_of`、`typecheck/blocks.rb` |
| defer の検査 | `typecheck.lm` の `check_defer`(T027・T029・T041)、`check_return`(T028・T042)、`check_try`(T040・T020) | `typecheck/defer.rb`・`statements.rb`・`try.rb` |
| ブロックの検査 | `check_do_block`・`bind_block_params`(T005・T009・W003)、`snapshot_vars`・`restore_vars`(環境の写し) | `typecheck/blocks.rb` の `in_block_scope` |
| 呼出し・`each` | `check_call`(T044・T009)、`check_block_invoke`、`check_each` | `typecheck/expressions.rb`・`arrays.rb` |
| 型付きの木の印 | `typed.lm` の `invoke_node`・`is_invoke`(`block(x)`) | `AST::BlockInvoke` |
| コード生成 | `codegen.lm` の `emit_defer`・`emit_do_block`・`emit_call_or_invoke`・`emit_each` | `compiler/statements.rb`・`blocks.rb` |
| ブロック型表 | `lbc.lm`(`block_types`)、`bytecode.lm`(`BcProgram.block_types`) | `bytecode/serializer/` |

## 実行コマンドと期待結果
```sh
ruby -Ilib bin/luma build examples/blocks.lm -o /tmp/c0.lbc          # C0
ruby -Ilib bin/luma build compiler/main.lm -o c1.lbc                 # C1 を作る(手順は docs/selfhost/status.md)
ruby -Ilib bin/luma exec c1.lbc -- build examples/blocks.lm -o /tmp/c1.lbc
cmp /tmp/c0.lbc /tmp/c1.lbc                                          # 一致
ruby -Ilib bin/luma exec /tmp/c1.lbc                                 # 66 + 60 のブロックの結果(examples/blocks.lm の戻り値)
bundle exec ruby -Ilib:test test/integration/sh3_defer_block_diff_test.rb
bundle exec ruby -Ilib:test test/integration/sh3_defer_block_mutation_test.rb
```

## 意図的な失敗例
- `defer do return 1 end`: `LUMA-T028`(defer の本体に return は書けない)。C0 と C1 で同じ位置・文言。
- `xs.each do |x| total = "s" end`(`total` は Int): `LUMA-T004`(ブロックの中の外側ローカルへの型違いの代入)。
- 関数型を第1引数・戻り値・ローカルの型・構造体のフィールドに書く: `LUMA-T043`。
- `f(1) do ... end` で `f` が関数型の引数を持たない: `LUMA-T044`。
- `defer do ... end` の中の `close_resource(h)`: C1 は「未対応」と表示して終了コード2(Host の組込みは範囲外。成功を装わない)。

## 実装の制約と、次に発展させる点
- ジェネリック関数・`module`・`require`・`interface`・`impl`・Host の組込み・ジェネリックな利用者定義 enum は未対応。C1 自身のソースがそれらを使うので、**C0→C1→C2→C3 の固定点はまだできない**。
- C1 の Verifier は defer・ブロックの命令とブロック型表、関数型の仮引数を未対応として扱い、`build` はその場合に検証せず `.lbc` を書く(ADR 0100 決定5・ADR 0101 決定6。C0 の `verify` が受理することをテストで確かめる)。
- 次: Loader・module(#78)、境界つきジェネリクスの型検査・単相化(#79)、Verifier の対応命令の拡張(#81)。
