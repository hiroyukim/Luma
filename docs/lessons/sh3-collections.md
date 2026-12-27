# 教材: SH3 の第2の縦スライス(文字列・Bytes・配列・Map のコンパイルを Luma で書く、Issue #76、ADR 0093・0094・0095)

## 解決する問題と理論用語
#75 で、Int・Bool・Unit だけの `build` を C1(Luma 製コンパイラ)に移した。この単位は、そこへ **文字列(補間を含む)・Bytes・配列・Map** を足す。足すと、型が **命令と表を決める** ようになる。

- **型付きの木**(typed AST): 型検査が、AST のノードに「そのノードの型」と「型付きの子」を付けた木を返し、コード生成がそれを読む。#75 の範囲では、`1 + 2` の命令は型に関係なかったので、検査済みの AST を直接読めた。今は違う。`"#{n}"` の `n` が Int なら `TO_S`(表示変換)が要り、String なら要らない。`xs.pop()` と `m.get(k)` は、結果の型 `Option[T]` の **列挙型表の添字** を命令に持つ。対象が Map か配列かで、`len` の命令が `MAP_LEN` か `ARRAY_LEN` に変わる。元の AST に型の欄を足さず、別の木(`Typed`)にするのは、不変の AST の役割を混ぜないため(CLAUDE.md 5節)。
- **単相化**(monomorphization): `Option[T]` はジェネリックな列挙型で、`pop` の結果は `Option[Int]`、`get` の結果は `Option[String]` のように、型引数ごとに具体的な型を1つ作る。C0 と C1 は、**作る順序** まで同じにする(列挙型表の添字が命令に入るため)。上限は128個で、超えると `LUMA-T022`。
- **型の表**: `.lbc` は、使った配列型(`array_types`)、Map型(`map_types`)、列挙型(`enums`)の表を持ち、`NEW_ARRAY 表の添字,個数`・`NEW_MAP 表の添字` が参照する。表は **その型を使う命令を出した順** に並び、同じ型は1つ。
- **trap**: 範囲外の添字(`xs[3]` で長さ3)・`bytes_get` の範囲外などは、コンパイルでは見つからず、**実行時に VM の命令が trap** にする(`LUMA-R003` など、終了コード1)。C1 は命令を出すだけで、C0 と同じ命令を出せば trap も同じになる。空の配列の `pop` は trap ではなく `None`(ADR 0059)。
- **差分テストと変異テスト**: #75 と同じ(spec 8節)。C0 と C1 の `.lbc`・診断・終了コード・`exec` の結果と trap を比べ、C1 にわざと誤りを入れて(65件)全件が検出されることを確かめる。

## 小さい入力例と変換前後
```
def main: Int
  xs = [10, 20]
  m = Map[String, Int]()
  m.set("a", xs[1])
  n = "n=#{m.len()}"
  xs.pop()
  bytesize(n)
end
```
C1 の `build` が出す `.lbc` を `disasm` で読むと(C0 の出力とバイト一致する。抜粋):
```
constant 2: "a"                      ← 文字列の定数(最初に使われた順。同じ内容は1つ)
constant 4: "n="
enum Option[Int](Some(Int), None)    ← `xs.pop()` の結果の型。型検査が作った列挙型表
array_type 0: Array[Int]             ← `[10, 20]` を作る位置で載った配列型表
map_type 0: Map[String,Int]          ← `Map[String, Int]()` で載ったMap型表
  0002 CONST 0
  0003 CONST 1
  0004 NEW_ARRAY 0,2                 ← 配列型表の添字 0、要素 2個
  0006 NEW_MAP 0                     ← Map型表の添字 0
  0010 LOAD_LOCAL 0
  0011 CONST 3
  0012 INDEX_GET                     ← xs[1]。範囲外なら実行時に trap(C1 は命令を出すだけ)
  0013 MAP_SET
  0015 CONST 4                       ← "n=" の部分
  0017 MAP_LEN
  0018 TO_S                          ← m.len() は Int なので表示変換(Span は部分のもの)
  0019 CONCAT 2                      ← 2個の部分を1つの文字列に
  0022 ARRAY_POP 0                   ← 結果は Option[Int](列挙型表の添字 0)。値は使わないので次で POP
  0025 STR_BYTESIZE                  ← 組込み関数 bytesize
```
C1 の構成(`compiler/`):

1. `ty.lm` の `Ty`: `TyString`・`TyBytes`・`TyArray(Ty)`・`TyMap(Ty, Ty)`・`TyOption(Ty)` を足した。名前(`Array[Int]`、`Map[String,Int]`)は C0 の型の記号と同じ書式。
2. `typed.lm`: `Typed`(ノード・型・子)と `TProgram`(署名・根・単相化した `Option[T]` の列)。
3. `typecheck.lm`: 配列の添字・リテラル・メソッド、Map のメソッド、補間、組込み関数を検査して `Typed` を作る。`Option[T]` は `instantiate_option` が列挙型表に載せる。
4. `codegen.lm`: `Typed` を後置順に読んで命令を出す。`emit_interpolation`・`emit_method`・`emit_call`。
5. `lbc.lm`: `ConstStr`・`array_types`・`enums`・`map_types` を書く。

## どのクラス・メソッド・データ構造に対応するか
| 理論・仕様 | C0(Ruby) | C1(Luma) |
|---|---|---|
| 型の記号 `:"Array[Int]"` | `Luma::Types`(`array_of`・`map_of`・`applied`) | `Ty`(列挙型)と `Luma::Ty.name` |
| 型付きの木 | `TypedNode`(`typecheck/typed_node.rb`) | `Typed`・`TProgram`(`typed.lm`) |
| 配列・Map の型検査 | `typecheck/{arrays,maps}.rb` | `typecheck.lm` の `check_array_literal`・`check_index`・`check_array_method`・`check_map_method`・`check_map_new` |
| 補間 | `check_interpolation`・`compiler/text.rb` | `check_interpolation`・`emit_interpolation` |
| `Option[T]` の単相化 | `instantiate`(`typecheck/instantiation.rb`) | `instantiate_option` |
| 組込み関数 | `Builtins::FUNCTIONS` | `symbols.lm` の `builtin_sig`・`builtin_opcode` |
| 型の表 | `Compiler#array_type_index`・`map_type_index` | `Luma::Bc.add_type`・`type_index` |
| `.lbc` の書出し | `Serializer::Encoder` | `lbc.lm` |

## 実行コマンドと期待結果
```sh
# C1 を C0 で作る(compiler/ の全ファイルが C1 の本体)
ruby --disable-gems -Ilib bin/luma build compiler/main.lm -o /tmp/c1.lbc
# C1 の build で .lbc を作り、C0 の exec で動かす(結果は C0 の build が作った .lbc と同じ)
ruby --disable-gems -Ilib bin/luma exec /tmp/c1.lbc -- build ex.lm -o ex.lbc
ruby --disable-gems -Ilib bin/luma exec ex.lbc          # → 3(ex.lm は上の例。`n=1` のバイト数)
ruby --disable-gems -Ilib bin/luma disasm ex.lbc        # 命令・表を読む
# 差分テストと変異テスト
bundle exec ruby -Ilib:test test/integration/sh3_collections_diff_test.rb       # C0/C1 の build の差分テスト
bundle exec ruby -Ilib:test test/integration/sh3_collections_mutation_test.rb   # 変異65件
```

## 意図的な失敗例
- **型エラー**(診断は C0 と同じ文面。`.lbc` は作らない。終了コード2):
  ```
  xs = [1]
  xs.push("a")     # → bad.lm:3:11: error[LUMA-T001]: argument of 'push' must be Int, got String
  ```
  ほかに、配列の要素の型の違い(`[1, true]`: `LUMA-T001`)、空の配列に型がない(`xs = []`: `LUMA-T025`)、Map のキーが Int・String・Bool でない(`LUMA-T069`)、`Array` の型引数の個数(`LUMA-T024`)、メソッドの個数・名前(`LUMA-T009`・`LUMA-T002`)、補間できない型(`"#{[1]}"`: `LUMA-T001`)、`Option[T]` が129個(`LUMA-T022`)。
- **実行時の trap**(コンパイルは成功する。`exec` が終了コード1):
  ```
  xs = [1, 2, 3]
  xs[3]            # → ex.lm:3:3: error[LUMA-R003]: array index 3 is out of range (length 3)
  ```
- **範囲外**(成功を装わない。終了コード2、stdout は空):
  ```
  xs: Array[Option[Int]] = []   # → luma: build は C1 では未対応です(bad.lm:2:13: Option 型。この単位の範囲は ...)
  ```
- **誤りを入れる**: `compiler/codegen.lm` の `emit_array_method` で `pop` の列挙型表の添字を落とすと、`.lbc` のオペランドが C0 と変わり、差分テストが不一致を出す(変異 `pop-without-option-operand`)。補間で `TO_S` を出す条件を逆にする変異 `interpolation-converts-strings-too` も同様。

## 実装の制約と、次に発展させる点
- **範囲**: Int・Bool・Unit・String(補間)・Bytes・`Array[T]`・`Map[K, V]`、文字列と Bytes の組込み関数10個。`examples/` のうち一致するのは10件(#75 の6件 + `strings`・`arrays`・`mir_array`・`mir_string`)。`stdlib/*.lm` は全件が `module`/`require`/`case` を使うので、この単位では C0 と一致する入力が無い(全件「未対応」と表示)。
- **型注釈の `Option[T]`・`Result[T, E]` は範囲外**(`pop`・`get`・`string_from_utf8` の結果としては扱える。取り出す `case` は #77)。Host の組込み(`host_*`・`open_resource`・`close_resource`)も範囲外。**C1 自身のソースはこれらを使うので、C0→C1→C2→C3 はまだできない**。
- **Verifier は未移植**(C0 の `exec` が検証する。#81)。HIR/MIR/SSA は SH4。
- **C1 の `build` は遅い**(Ruby 製 VM の上)。小さい入力で約1秒。高速化は主張しない。
- **次に発展させる点**: 構造体・列挙型・`case`・`Result`・`try`(#77)、`module`・`require`(#78)、ジェネリクス(#79)、`defer`・`do`(#80)、Verifier(#81)、固定点(#82)。
