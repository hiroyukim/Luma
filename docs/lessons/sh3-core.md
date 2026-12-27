# 教材: SH3 の最初の縦スライス(Int/Bool/Unit のコンパイルを Luma で書く、Issue #75、ADR 0088・0091・0092)

## 解決する問題と理論用語
セルフホストの第3段階 SH3 は、**バックエンド**(名前解決・型検査・コード生成・`.lbc` の書出し)を Luma で書き直す。一度に全部は大きいので、**縦の最小スライス**を1本通す: Int・Bool・Unit だけを扱い、字句・構文(SH2)から `.lbc` の書出しまでを、C1(Luma 製コンパイラ)だけで完結させる。

- **縦のスライス**: 機能(文字列・配列…)を横に広げる前に、1つの狭い範囲で、入口(`build`)から出口(`.lbc`)までの全工程を通す。工程どうしの受け渡し(AST → 型検査 → バイトコード → JSON)が、小さい範囲で確かめられる。
- **サブセットと全機能の区別**(spec 4節): 範囲外の構文は「未対応」と表示して非0で終わる。成功を装うスタブにしない。
- **差分テスト**(spec 8節): 同じ入力で C0(Ruby)と C1(Luma)の `build` を比べる。`.lbc` のバイト列・診断(code・位置・文言)・終了コード・`exec` の結果と trap が一致すること。
- **変異テスト**: C1 の生成コードにわざと誤りを入れ、差分テストが失敗することを確かめる(39件。一致しているだけでは、検査が空振りでないことの証明にならない)。
- **決定的な出力**(spec 3節): キーの順序・末尾の改行・ソースの識別(basename)を固定し、cwd やパスの書き方に依存させない。

## 小さい入力例と変換前後
```
def sq(n: Int): Int
  n * n
end

def main: Int
  total = 0
  while total < 3
    total = total + sq(1)
  end
  total
end
```
C1 の `build` が出す `.lbc` を `disasm` で読むと(C0 の出力とバイト一致する):
```
constant 0: 0           ← 定数表(最初に使われた順。同じ値は1つ)
constant 1: 3
constant 2: 1
constant 3: unit
function sq(Int): Int [index=0 locals=1 entry=2]       ← 関数表(定義順。entry は命令列の位置)
function main(): Int [index=1 locals=1 entry=6]
  0000 CALL 1,0           ← 入口: main(関数の添字 1、引数 0個)を呼ぶ
  0001 HALT
  sq:
  0002 LOAD_LOCAL 0       ← n(slot 0)。左から右に積む
  0003 LOAD_LOCAL 0
  0004 MUL
  0005 RETURN
  main:
  0006 CONST 0            ← total = 0
  0007 STORE_LOCAL 0
  0008 LOAD_LOCAL 0       ← while の条件(後置順: total, 3, <)
  0009 CONST 1
  0010 LT
  0011 JUMP_IF_FALSE 20   ← false なら 20(ループの後)へ
  ...  本体 ... 0016 STORE_LOCAL 0
  0017 CONST 3            ← 代入式の値(Unit)。文として捨てるので
  0018 POP                  POP する(while の本体はブロックの値を積む)
  0019 JUMP 8             ← 条件へ戻る
  0020 LOAD_LOCAL 0       ← 末尾の式 total が戻り値
  0021 RETURN
```
短絡 `a && b` は `a; JUMP_IF_FALSE L1; b; JUMP L2; L1: CONST false; L2:`(`b` は a が true のときだけ評価される)。`/`・`%` は `DIV`・`REM` の命令1つで、0方向への切捨てと `a == (a / b) * b + a % b` の恒等式は VM が守る(C0 と同じ命令列なので、C1 は規則を再実装しない)。

## どのクラス・メソッド・データ構造に対応するか
| 理論・工程 | C0(Ruby) | C1(Luma、`compiler/`) |
|---|---|---|
| 型 | シンボル `:Int :Bool :Unit :Never` | `ty.lm` の列挙型 `Ty`(`TyInt`・`TyBool`・`TyUnit`・`TyNever`。`Never` は `return` で終わるブロックの内部型で、どの型にも合う) |
| シンボル表 | Resolver の表、`@functions` | `symbols.lm` の `SymbolTable`(`Map[String, FnSig]` と、定義順の名前の `Array`。`Map` は挿入順を保つので決定的) |
| 範囲の検査(C1 だけ) | なし | `subset.lm` の `Luma::Subset.check`(最初の範囲外の位置と名前) |
| Resolver | `resolver.rb` | `resolver.lm`(修飾名の呼出し `Foo::bar(1)` を `LUMA-T046` にするだけ。モジュールは範囲外) |
| 型検査(流れの解析) | `type_checker.rb`・`typecheck/{statements,expressions}.rb` | `typecheck.lm`。変数の型は `Map`、「代入済みの名前の集合」は不変の列挙型 `Flow`(`FlowDead` は return の後ろ)。`if` の合流は共通部分、`while`・短絡の右辺の代入は後ろへ持ち越さない |
| コード生成 | `compiler.rb`・`compiler/*.rb` | `codegen.lm`(後置順。分岐先は `patch` で埋め戻す。ローカル slot は関数ごとの `Map`、定数は `bytecode.lm` の `add_const`) |
| バイトコード | `bytecode/program.rb` | `bytecode.lm`(`Instr`・`FnEntry`・`BcProgram`・列挙型 `Operand`・`Const`) |
| Serializer | `bytecode/serializer.rb` | `lbc.lm`(キーの順序・任意精度の整数は10進文字列・末尾の改行。整形は `json.lm`) |
| 入口 | `cli/lbc_commands.rb` の `run_build` | `cli.lm` の `run_build`・`build.lm` の `Luma::Build.compile` |

状態は、構造体のフィールドに書かない(ADR 0079)。関数ごとに状態の構造体を作り直し、中の `Map`・`Array` を変更する。`NDef` の形を知るのは `ast_access.lm` だけ(Parser が `NDef` に項目を足したときに直す場所を1つにするため)。

## 実行コマンドと期待結果
```sh
ruby --disable-gems -Ilib bin/luma build compiler/main.lm -o /tmp/c1.lbc                 # C0 が C1 をコンパイルする
ruby --disable-gems -Ilib bin/luma exec /tmp/c1.lbc -- build examples/functions.lm -o /tmp/f1.lbc   # C1 が build する
ruby --disable-gems -Ilib bin/luma build examples/functions.lm -o /tmp/f0.lbc
cmp /tmp/f0.lbc /tmp/f1.lbc && echo identical                                         # 期待: identical
ruby --disable-gems -Ilib bin/luma exec /tmp/f1.lbc                                   # 期待: 9(stdout)、終了コード 0
bundle exec ruby -Ilib:test test/integration/sh3_core_diff_test.rb                    # 差分テスト(約1分)
bundle exec ruby -Ilib:test test/integration/sh3_core_mutation_test.rb                # 変異テスト39件(約1分)
```

## 意図的な失敗例
- **型エラー**(診断は C0 と同じ文面。`.lbc` は作らない。終了コード2):
  ```
  def main: Int
    x = 1
    x = true     # → bad.lm:3:3: error[LUMA-T004]: cannot assign Bool to 'x' of type Int
    x
  end
  ```
  ほかに、未初期化の読み出し(`LUMA-T003`)、`if`/`while` の条件が Bool でない(`LUMA-T006`)、戻り型の違い(`LUMA-T007`)、`if` の枝の型の違い(`LUMA-T008`)、引数の個数(`LUMA-T009`)、`main` がない・引数がある(`LUMA-T012`)、修飾名(`LUMA-T046`)。
- **範囲外**(成功を装わない。終了コード2、stdout は空):
  ```
  x = Some(1)  # → luma: build は C1 では未対応です(oos.lm:2:7: コンストラクタ Some。この単位の範囲は ...)(文字列・配列・Map は #76 で範囲内になった。docs/lessons/sh3-collections.md)
  ```
- **誤りを入れる**: `compiler/codegen.lm` の `emit_binary` で、左右の式を出す順を入れ替えると、`1 - 2` のような式の `.lbc` が C0 と変わり、差分テストが不一致を出す(変異 `binary-operands-emitted-right-first`)。

## 実装の制約と、次に発展させる点
- **範囲**: Int・Bool・Unit だけ。文字列・配列・構造体・列挙型・`case`・`try`・`defer`・`do` ブロック・ジェネリクス・`module`・`require`・`interface`・`impl` は「未対応」。`examples/` のうち範囲内は6件(`arithmetic`・`functions`・`egraph`・`egraph_compare`・`mir`・`opt`)と `bench/workloads/{fib,loop}.lm`。C1 自身のソースは範囲外の構文を使うので、**C0→C1→C2→C3(自己コンパイル)はまだできない**。
- **Verifier は未移植**(生成した `.lbc` は C0 の `exec` が検証する)。HIR/MIR/SSA は SH4。型付きの木は作っていない(この範囲では型がコード生成を変えない。型で命令が変わる範囲を足すときに作る。ADR 0088 決定2)。
- **C1 の `build` は遅い**(Ruby 製 VM の上で動く)。小さい入力で約1秒(`bench/workloads/loop.lm` で 0.8 秒)。高速化は主張しない。
- **C0 の変更(小さい)**: 単相化の上限を32→128(ADR 0088 決定5)、`.lbc` の空の配列を `[]` に固定(ADR 0091)、書出し失敗の文言(ADR 0092)。
- **次に発展させる点**: 文字列と配列(`STR_*`・`ARRAY_*` の命令、型で命令が変わるので型付きの木)、構造体・列挙型・`case`、`module`・`require`(Loader)、Verifier、そして C1 のソース自身を範囲に入れて固定点の検査へ。
