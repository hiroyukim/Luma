# 教材: Verifier を Luma で書く(バイトコードの実行前検証、Issue #81、ADR 0096・0097・0098)

## 解決する問題と理論用語
`.lbc`(バイトコードの JSON)は、人が書き換えたり、壊れたコンパイラが出したりしうる。VM が壊れたバイトコードをそのまま実行すると、スタックの底を割る・範囲外のローカルを読む・存在しない関数を呼ぶといった**実装の不具合**が、利用者のプログラムの trap と見分けがつかなくなる。そこで、**実行の前に**バイトコードを検査する(Verifier。CLAUDE.md 第6節)。不正なら `LUMA-V0xx` で拒否し、実行時の trap(`LUMA-R…`)とは区別する。

- **構造検査**: 到達できるかどうかに関係なく全命令を見る。opcode が既知か、オペランドの形と範囲(定数表・ローカル slot・分岐先・CALL)、分岐先が同じ関数の中か、関数表が整っているか、HALT・RETURN の置き場所。
- **流れ検査(前向きデータフロー解析)**: 関数ごとに、到達可能な命令だけを小さい番号から処理し、**値スタックの型の列**と**ローカルの型(未初期化は None)の列**を持ち回る。分岐が合流する所では、スタックの高さと型の一致を要求し、ローカルは**共通部分**だけを残す(片方で未初期化なら未初期化)。状態の取りうる値は有限(束)なので必ず止まる。
- **差分テスト**(spec 8節): 同じ .lbc を C0 の Verifier と C1 の Verifier にかけ、結果(診断の code・位置・メッセージ・終了コード)を比べる。
- **変異テスト**: Verifier にわざと緩い変更(C0)や誤り(C1)を入れ、差分テストが不一致を出すことを確かめる。

## 小さい入力例と変換前後
```
def main: Int
  x = 1 + 2
  x
end
```
`luma build` が出す .lbc(`disasm` で読む)は `CALL 0,0; HALT; main: CONST 0; CONST 1; ADD; STORE_LOCAL 0; LOAD_LOCAL 0; RETURN`。C0 でも C1 でも、次のとおり合格する。

```
$ luma verify ex.lbc
ok: verified 8 instructions, 1 functions
```
同じ .lbc の `ADD` の右の定数(`CONST 1`)を Bool の定数に書き換える(手書きの不正な .lbc)と、`ADD` で右の型が `Bool` になり、拒否される(stdout は空、終了コード2)。

```
error[LUMA-V012]: right operand of ADD must be Int, got Bool
```
.lbc に元のソース(`source`)が埋め込まれていると、`exec` と同じく位置が付く(列は Unicode スカラー値単位、Span は UTF-8 のバイト位置):
```
p.lm:2:6: error[LUMA-V012]: right operand of ADD must be Int, got Bool
```
分岐の片方でしか代入していないローカルを合流の後で読むと、`LUMA-V009`(`local 0 may be read before it is assigned`)。分岐の合流でスタックの高さが違えば `LUMA-V008`(`branch merge at N: stack [] vs [:Int]`)。

## どのクラス・メソッド・データ構造に対応するか
| 理論・工程 | C0(Ruby、`lib/luma/bytecode/`) | C1(Luma、`compiler/`) |
|---|---|---|
| 検証の入力 | `Program`・`Instruction`・`Function` | `vprog.lm`: `VProg`・`VInstr`・`VFn`・`VOperand`(opcode は文字列、オペランドは なし/整数/整数のリスト) |
| 構造検査 | `verifier/structure.rb`・`operands.rb`・`function_table.rb` | `verify.lm`: `check_structure`・`check_function_table`・`check_region`・`check_operand`・`check_terminator` |
| 流れ検査 | `verifier/flow.rb`・`effects.rb`・`value_effects.rb` | `verify.lm`: `check_flow`・`successors`・`merge_changed`・`apply`(状態は不変の `FState` と、命令ごとの `Array[Option[FState]]`) |
| 命令の表 | `Structure::SHAPES` | `verify_ops.lm`: 範囲内の21個の `Vx` と、C0 が知る範囲外の名前(test が C0 の表と一致を検査) |
| `.lbc` の読込み | `serializer/decoder.rb`・`fields.rb`(標準の `JSON.parse`) | `lbc_read.lm`(形の検査。B001〜B004)と `jread.lm`(自前の JSON 読込み) |
| 診断に埋める Ruby の `inspect` | (Ruby 自身) | `rbinspect.lm`(`nil`・`[1, 2]`・`:Int`・`:"Array[Int]"`)・`inspect.lm` |
| 入口 | `CLI#run_verify`(新設)・`exec`・`disasm` | `cli.lm` の `run_verify`。`build.lm` は `.lbc` を書く前に検証する |

## 実行コマンドと期待結果
```sh
ruby --disable-gems -Ilib bin/luma build compiler/main.lm -o /tmp/c1.lbc     # C1 を C0 で作る
ruby --disable-gems -Ilib bin/luma build examples/functions.lm -o /tmp/f.lbc
ruby --disable-gems -Ilib bin/luma verify /tmp/f.lbc                        # C0: ok: verified 24 instructions, 2 functions
ruby --disable-gems -Ilib bin/luma exec /tmp/c1.lbc -- verify /tmp/f.lbc    # C1: 同じ出力(終了コード0)
bundle exec ruby -Ilib:test test/integration/sh3_verify_diff_test.rb         # C0/C1 の verify の差分テスト
bundle exec ruby -Ilib:test test/integration/sh3_verify_mutation_test.rb     # 変異テスト(C1 39件・C0 10件)
```
C1 の `build` も、`.lbc` を書く前に同じ検証をする。コード生成にわざと誤りを入れると、バイト列の不一致に加えて `LUMA-V0xx` で拒否され、出力のファイルは作られない。

## 意図的な失敗例
- スタック不整合: `CONST 0; ADD; HALT` → `LUMA-V003 stack underflow at ADD`。`HALT` の値が2つなら `LUMA-V004`。
- 不正な分岐先: `JUMP 99`(関数の外)→ `LUMA-V007`。関数の末尾の一つ先(`JUMP 5`、関数の命令は 2〜4)も拒否する(領域は半開区間)。
- 型の合わないオペランド: Bool の定数を `ADD` に渡す → `LUMA-V012`。`==` は Unit どうしを比べられない(`LUMA-V012`)。
- 未定義の関数: `CALL 3,0`(関数表に無い)→ `LUMA-V002`。引数の個数が違えば `LUMA-V010`。
- 読込みの失敗: JSON でない → `LUMA-B001`、`format_version` が違う → `LUMA-B003`、`instructions` が配列でない → `LUMA-B004`(Verifier の前に拒否する)。
- **未対応**: 文字列の定数や `CONCAT` を含む .lbc は、C1 は検証せず `luma: verify は C1 では未対応です(命令 CONCAT(3番目)。この単位の範囲は Int・Bool・Unit だけ)`(終了コード2)。成功を装わない。C0 は検証できる。

## 実装の制約と、次に発展させる点
- **範囲**: Int・Bool・Unit の命令21個(CONST・NEG・算術・比較・LOAD/STORE_LOCAL・POP・JUMP・JUMP_IF_FALSE・CALL・RETURN・HALT)。文字列・構造体・配列・列挙型・Map・Bytes・fd・Host・defer・ブロックの命令45個と、その表は**未対応**(#77〜#80 が足す)。`examples/` のうち C0 が単独で build できる29件を C1 の `verify` にかけると、8件を受理し、21件(文字列・構造体・配列・列挙型などを使うもの)は「未対応」になる(C0 は29件とも受理する)。**全機能の Verifier ではない**。
- **C0 と違う点**(隠さない): B001 の後ろの文言(C0 は Ruby の json のメッセージで、版で変わる)、JSON のコメント・対のないサロゲートの扱い、範囲外の要素と範囲内の違反が両方ある .lbc(C0 は違反を、C1 は未対応を出す)、関数署名の `Array[…]`・`Map[…]` の中身の検査。
- **Ruby 製 Verifier**: C1 自身の .lbc を C0 の `exec` が読むとき、Ruby 製の Verifier は動く(実行基盤)。C1 の `verify`・`build` の判定がそれを使わないことは、差分テストと、C0 の Verifier を緩める変異で確かめる。
- 次: #77〜#80 が命令を足すたびに、`verify_ops.lm` の範囲と `verify.lm` の効果を広げ、`.lbc` の全件(`examples/` の全件)を C1 が受理するようにする。その後に HIR/MIR/SSA の Verifier(SH4)。
