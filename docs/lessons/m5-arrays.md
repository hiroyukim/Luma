# M5: 配列 `Array[T]`・添字・push/set

## 解決する問題と理論用語
同じ型の値を並べて扱う。**単一要素型**(homogeneous)は、全要素が同じ型 `T` であること。配列は構造体と違い **可変の参照型** で、`b = a` は同じ配列を指し(**別名**、alias)、片方の `push`/`set` がもう片方から見える。**範囲外アクセス**は型では防げないので実行時の **trap**(LUMA-R003)にする。仕様の根拠は設計書3.4・3.6、添字と型適用の区別は ADR 0016 第1節、細部は ADR 0017(暫定)。

## 小さい入力例と変換前後
```ruby
def main: Int
  values = [1, 2, 3]
  values.push(4)
  values.set(0, 10)
  values[0] + values[3]   # 14
end
```
`ruby -Ilib bin/luma ast --json` では `ArrayLit`・`MethodCall(push)`・`Index` になる。`values[0]` はParserが `Index(Var(values), Int(0))` として読み、型検査が「`values` はローカルの `Array[Int]`」と解決して添字と決める(ADR 0016: `f[Int](x)` の型適用と同じ形を、名前解決で区別する)。

バイトコード(抜粋): `CONST 1; CONST 2; CONST 3; NEW_ARRAY 0,3`(配列型表の0番 `Array[Int]`、要素3個)、`INDEX_GET`、`ARRAY_PUSH`、`ARRAY_SET`。`run --trace` で値スタックが `[[1, 2, 3]]` のように配列を含む様子を見られる。空配列 `[]` は要素型を決められないので、`xs: Array[Int] = []` のように型付き宣言の初期値としてだけ書ける。

## 理論と実装の対応
| 理論・概念 | 実装 |
|---|---|
| 配列の構文(リテラル・添字・メソッド呼出し・型 `Array[T]`) | `Parser::Primaries#parse_array_literal`、`Parser::Expressions#parse_postfix`、`AST::ArrayLit`/`Index`/`MethodCall`、`AST::TypeRef#args` |
| 型の表記 | `Luma::Types`(`:"Array[Int]"`。構造体名・組込み型名と同じ記号の空間) |
| 添字と型適用の区別、要素型の検査 | `TypeChecker::Arrays`(`T001` 型違い、`T024` 型引数、`T025` 空配列) |
| 値は左から右に評価 | 対象 → 添字 → 値の順に積み、すべて評価してから範囲を検査(`Compiler::Arrays`) |
| 範囲外のtrap | `VM::ValueOps#checked_position`、`Evaluator#checked_index`、`Trap.index_out_of_range` |
| 可変オブジェクトと自作GC | `Heap` の種別 `:array`(`Heap::Arrays`)。要素はObjRefを含み、マークは既存の走査で追跡する |
| 実行前の安全検査 | `Verifier::ArrayTable`(`V014`)、`Verifier::ArrayEffects`(命令の型) |
| 基準となる意味 | `Evaluator#eval_array`。VM・`--gc-stress` のVMとの差分テストで値とtrapを比較 |

## 実行コマンドと期待結果
```sh
ruby -Ilib bin/luma run examples/arrays.lm                # => 90
ruby -Ilib bin/luma run --trace examples/arrays.lm        # NEW_ARRAY / ARRAY_PUSH / INDEX_GET を含むtrace
ruby -Ilib bin/luma run --gc-stress examples/arrays.lm    # => 90(毎割当てで回収しても同じ)
ruby -Ilib bin/luma build examples/arrays.lm -o /tmp/a.lbc && ruby -Ilib bin/luma disasm /tmp/a.lbc
```
`examples/arrays.lm` は `[10, 20, 30]` に 40 を足し、先頭を 0 に置き換えた4要素の合計 90。

意図的な失敗例。

```
xs = [1]; xs[2]                  # 実行時 LUMA-R003(範囲外。終了コード1)
xs.set(1, 5)                     # 実行時 LUMA-R003(set は拡張しない。追加は push)
[1, true]                        # LUMA-T001 要素の型が揃っていない
xs[true]                         # LUMA-T001 添字は Int
xs = []                          # LUMA-T025 要素型を決められない
n: Array = [1]                   # LUMA-T024 型引数が無い
xs.size()                        # LUMA-T002 未知のメソッド(長さは `len`、末尾の取り出しは `pop`。下の「M7: len と pop」)
```
手書きのバイトコードで配列型表に未知の要素型を書くと、Verifierが LUMA-V014 で実行前に拒否する。

## 実装の制約と次に発展させる点
- スライス、添字代入(長さ `len` と `pop` は下の追記で対応)、配列の比較・表示変換は未対応。走査には長さを別に持つ必要がある(`examples/arrays.lm` は個数 `n` を渡す)。
- 添字の `[ ]` とジェネリクスの型適用 `f[Int](x)` の区別は添字側だけ実装した。型適用そのものはジェネリクスの単位。
- 配列はタスク間で共有できない(コピー境界はM10で決める)。
- 次は長さAPIを含むコレクションの拡充か、列挙型・`case/in`(M6)。

## 追記(Issue #51、ADR 0058・0059): `len` と `pop`
解く問題: 走査やバッファに「いまの要素数」と「末尾の取り出し」が要る(個数を別の変数で持ち回らない)。

```
xs: Array[Int] = []
xs.push(4)
xs.push(8)
xs.len()                         # => 2 (Int)
xs.pop()                         # => Some(8)  xs は [4] になる
xs.pop(); xs.pop()               # 2回目で空になり、3回目は None
```
- `xs.len(): Int` は要素数。空は 0。
- `xs.pop(): Option[T]` は末尾を取り除いて `Some` で返す。**空なら `None`** (trapにしない)。空は予期できる失敗なので値で表し、`case/in` で分岐する。添字の範囲外 `xs[i]` は従来どおり trap `LUMA-R003`(プログラムの誤り)。

対応するコード。型検査 `TypeChecker::Arrays` の `METHODS`(`pop` の結果 `Option[T]` はその場で単相化)、評価器 `eval_array_method`、コード生成 `Compiler::Arrays#emit_array_method`、VM `array_pop`、Verifier `ArrayEffects#array_pop`。`len` は `each` が使う既存の `ARRAY_LEN`、`pop` だけ新しい命令 `ARRAY_POP`(オペランドは `Option[T]` の列挙型表の添字)。

```sh
ruby -Ilib bin/luma run --trace p.lm        # ARRAY_LEN / ARRAY_POP が値スタックに現れる
ruby -Ilib bin/luma run --gc-stress p.lm    # 同じ結果(取り除いた要素は Some の割当て中も保たれる)
```
意図的な失敗例: `xs.len(1)` / `xs.pop(1)` は LUMA-T009、`5.len()` は LUMA-T001、`xs.pop() do ... end` は LUMA-T044。
制約: `luma ir` / `--via mir` は `len`・`pop` を使うと LUMA-H001(MIR対応は別Issue)。`Map`・`Set`・挿入・削除・部分列は未対応。
