# 教材: Verifier を Luma で書く(バイトコードの実行前検証、Issue #81、ADR 0096・0097・0098・0108)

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

## 完全な検証の追加部分(ADR 0108)
- **型の表の検査の順序**(C0 と同じ): 空(V005)→ 列挙型の名前(V015)→ 構造体表(V013)→ 列挙型の変種(V015)→ 配列型表・Map型表(V014)→ ブロック型表(V017)→ 関数表(V011)。構造体表の名前は組込み型名(`Int`・`Bool`・`Unit`・`String`・`Bytes`・`Never`・`Array`・`Map`・`Fn`)と衝突せず、空でなく、重複しない。
- **defer・ブロックの領域**: `DEFER` の本体は後ろの `DEFER_END` までで、`RETURN`・`HALT`・入れ子の `DEFER` を含まず、本体を出入りする分岐が無く、スタックは入口と同じ(V016)。`MAKE_BLOCK` の本体は後ろの `BLOCK_END` までで、結果をちょうど1つ(戻り型)残し、`RETURN`・`DEFER` を含まず、本体が重なるときは入れ子(V017)。本体の `STORE_LOCAL` は、外側の型を壊さない(V018)。

## 意図的な失敗例
- スタック不整合: `CONST 0; ADD; HALT` → `LUMA-V003 stack underflow at ADD`。`HALT` の値が2つなら `LUMA-V004`。
- 不正な分岐先: `JUMP 99`(関数の外)→ `LUMA-V007`。関数の末尾の一つ先(`JUMP 5`、関数の命令は 2〜4)も拒否する(領域は半開区間)。
- 型の合わないオペランド: Bool の定数を `ADD` に渡す → `LUMA-V012`。`==` は Unit どうしを比べられない(`LUMA-V012`)。
- 未定義の関数: `CALL 3,0`(関数表に無い)→ `LUMA-V002`。引数の個数が違えば `LUMA-V010`。
- 読込みの失敗: JSON でない → `LUMA-B001`、`format_version` が違う → `LUMA-B003`、`instructions` が配列でない → `LUMA-B004`(Verifier の前に拒否する)。
- 文字列・表の違反(ADR 0108): `CONCAT 2` の部品が Int → `LUMA-V012 part of CONCAT must be String, got Int`。構造体表に同じ名前が2つ → `LUMA-V013`。配列型表の項目が `Array[…]` でない → `LUMA-V014`。列挙型の変種に未知の型 → `LUMA-V015`。
- defer・ブロック(ADR 0108): 本体の中の `RETURN` → `LUMA-V016`(defer)・`LUMA-V017`(ブロック)。本体がスタックの下の値を消す → `LUMA-V016`。ブロック本体が外側のローカルへ別の型を `STORE_LOCAL` する → `LUMA-V018`。
- **未対応は無い**: ADR 0096 の第1段にあった「未対応」の表示(範囲外の命令・表・型)は、ADR 0108 で無くなった。C1 の `verify` は C0 と同じ診断を出す。

## 実装の制約と、次に発展させる点
- **範囲(ADR 0108)**: C0 の命令66個すべて(Int・Bool・Unit・文字列・Bytes・構造体・列挙型・配列・Map・fd・Host・資源・defer・ブロック)と、構造体表・列挙型表・配列型表・Map型表・ブロック型表、文字列の定数、`String`・`Bytes`・`Array[…]`・`Map[…]`・`Fn[…]` の型。型は**名前の文字列**で持ち(C0 は Symbol)、`vtypes.lm` が括弧の深さを数えて組み立て・分解する。`examples/` のうち C0 が単独で build できる全件を、C1 の `verify` が受理する。C1 の `build` は、すべての命令・表を、`.lbc` を書く前に検証する(ADR 0100 決定5を置き換えた)。
- **C0 と違う点**(隠さない): B001 の後ろの文言(C0 は Ruby の json のメッセージで、版で変わる)、JSON のコメント・対のないサロゲートの扱い、Ruby の `inspect` が出す未割当の符号位置の表記。
- **Ruby 製 Verifier**: C1 自身の .lbc を C0 の `exec` が読むとき、Ruby 製の Verifier は動く(実行基盤)。C1 の `verify`・`build` の判定がそれを使わないことは、差分テストと、C0 の Verifier を緩める変異で確かめる。
- 次: HIR/MIR/SSA の Verifier(SH4)。C1 が C1 自身を読み込んで実行する(Ruby 製 Verifier を通らない)のは、Ruby を要らなくするネイティブ実行の段階(未着手)。
