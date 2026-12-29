# Std::Array: 配列の挿入・削除・部分列・連結(Issue #95、ADR 0128)

## 解決する問題と理論用語
組込みの `Array` は `len`・`pop`・`push`・`set`・添字だけ(ADR 0059)。エディタが行を挿入・削除するには、途中の要素を動かす操作が要る。これを**組込みの命令を増やさず**、Luma のジェネリック関数(単相化。ADR 0022・0101)で書く。論点は3つある。(1) **範囲外**を trap にするか値(`Option`)で返すか。(2) **破壊的**(その場で変える)か**非破壊**(コピー)か。(3) 要素の**等価比較**を型パラメータでどう書くか(境界が要る)。ADR 0128 は、`None`・非破壊・具体型の `index_of` を暫定で選んだ。

## 小さい入力例
```
require "std/io"
require "std/array"

def main: Unit
  xs = [10, 20, 30]
  case Std::Array.insert[Int](xs, 1, 15)
  in Some(ys)
    puts("#{ys[0]} #{ys[1]} #{ys[2]} #{ys[3]} / #{xs.len()}")   # => 10 15 20 30 / 3
  in None
    puts("out of range")
  end
end
```
`xs` は変わらない(長さ3のまま)。`ys` は新しい配列。

## 対応表
| 関数 | 範囲 | 結果 |
|---|---|---|
| `insert[T](xs, i, v)` | `0 <= i <= 長さ` | `Some(新しい配列)`、範囲外は `None` |
| `remove_at[T](xs, i)` | `0 <= i < 長さ` | 同上 |
| `slice[T](xs, start, len)` | `0 <= start`、`0 <= len`、`start + len <= 長さ` | 同上(`Std::Bytes.slice` と同じ範囲) |
| `concat[T](a, b)` | 全域 | 新しい配列 |
| `index_of_int(xs, v)`・`index_of_string(xs, v)` | | 最初の位置 `Some(i)`、無ければ `None` |

実装は `stdlib/array.lm`。内部の `append_range[T](out, xs, from, to)` が、`out` の末尾へ `xs[from..to)` を `push` で足す。コピーが O(n) なのは、ここのループによる。`String` の等価は `to_bytes` と `Std::Bytes.equals`(`String` に `==` が無いため)。

## 実行コマンドと期待結果
```sh
bundle exec ruby -Ilib:test test/unit/std_array_test.rb   # 参照評価器・VM・--gc-stress のVMが一致
```

## 意図的な失敗
範囲外は trap ではなく `None`(`insert[Int]([10, 20, 30], 4, 1)` は `None`)。ただし、**型引数を省く**と型検査が止める。

```
Std::Array.insert([10, 20, 30], 1, 15)
# error[LUMA-T024]: function 'Std::Array::insert' takes 1 type argument(s), got 0; write Std::Array::insert[Type](...)
```
`index_of` に Bool や構造体の配列は渡せない(`index_of_int` は `Array[Int]` だけ。型違いは LUMA-T001)。

## 実装の制約と発展
- 非破壊のコピーなので、ループで繰り返すと O(n^2)。大量の挿入は `push` で貯めてから一度に作る(`Std::Bytes` の `from_array` と同じ考え方)。
- 要素のコピーは浅い。要素が配列なら、結果と入力が同じ内側の配列を共有する(コピー境界は外側だけ)。
- ジェネリックな `index_of` は、等価比較のインターフェース(`Eq` 相当)の後。ジェネリックな構造体(#92)は要らない。
- MIR は未対応(`len`・`pop` を使うため LUMA-H001。ADR 0059)。
