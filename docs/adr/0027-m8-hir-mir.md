# ADR 0027: 型付きHIRとMIR/CFG(Issue #26)の最初の縦の1単位

日付: 2026-12-25 / 状態: 承認済み(2026-12-25、luma-cycleが自動承認。ユーザー委任)。根拠は設計書4節(コンパイラの構成と境界)、6節(MIR)、10節(`luma hir` / `luma ir`)、12節(M8)。

## 範囲
Issue #26 の受け入れ条件は、言語全体(struct/enum/array/defer/do/ジェネリクス/module/interface)を含めると1回では大きすぎる。そこで、受け入れ条件4項目を**満たす最小の縦の1単位**に絞る。
- 対象: `Int`/`Bool`/`Unit`、ローカル変数(宣言・代入)、算術・比較・短絡(`&&` `||`)、`if/elsif/else`、`while`、トップレベル関数の定義と呼出し(再帰・相互再帰)、末尾式の戻り値と `return`、ゼロ除算・再帰上限のtrap。単一式のプログラム(M1〜M3)も、その式を本体とする `main` として扱う。
- 範囲外(`LUMA-H001` で拒否。黙って成功させない): 文字列・`Bytes`・構造体・列挙型・配列・`case`/`try`・`defer`・`do` ブロック・ジェネリクス・`module`/`require`・`interface`/`impl`・組込み関数。SSA・最適化・MIRの `phi` は Issue #27。

## 受け入れ条件との対応
| 受け入れ条件 | 満たし方 |
|---|---|
| HIR/MIR/ASTの型と役割を分離 | `Luma::HIR`(名前・型が解決済みの木)、`Luma::MIR`(CFG)、`Luma::AST`(構文)は別の名前空間・別のデータ型。HIRは `SymbolId`/`TypeId`、MIRは `ValueId`/`BlockId` を持つ。すべて不変(`Data`)で、変換は新しい値を返す |
| MIR検証器(終端・到達可能性) | `MIR::Verifier`(LUMA-M001〜M008)。終端・到達可能性・ジャンプ先・ValueIdの使用に加え、参照と型 |
| `luma hir` / `luma ir` 出力 | `Luma::CLI::IrCommands`。`HIR::Printer`・`MIR::Printer` の木・ブロック表示 |
| 参照評価器・非最適化VMと値・trapが一致 | `MIR::BytecodeGen`(MIR→既存バイトコード→VM)と `MIR::Interpreter`(MIRを直接実行)を、参照評価器・AST経路のVMと比較する差分テスト(固定seedのランダムも) |

## 暫定判断(目立たせる)
1. **IDの置き場所。** 設計書4節の表は、TypeChecker→HIR に `TypeId`・`SymbolId`、HIR→MIR に `BlockId`・`ValueId` を渡すとする。HIRは `SymbolId`(関数・ローカル)と `TypeId`(`Int=t0 Bool=t1 Unit=t2 Never=t3` の固定の型表)を持ち、`ValueId`/`BlockId` はMIRだけが持つ。IDは別クラスで、同じ添字でも等しくならない。
2. **経路は並存させる。** 設計書4節は「M8でHIR→MIR経路に置き換える」「変換経路はCLI上で明示し、結果比較で互換性を確認する」とする。範囲が言語の一部なので、**既定の `luma run` は従来のAST→バイトコード経路のまま**にし、`luma run --via ast|mir|mir-interp`(`--via=mir` も可)で明示的に選ぶ。置き換え(既定の切替)は、範囲外の構文を覆えてから。`mir-interp` は `--trace`・`--gc-*` を使わない(バイトコードを介さないため)。
3. **MIRは可変ローカル(SSAではない)。** 命令は `Const / LoadLocal / StoreLocal / Unary / Binary / Call`、終端は `Jump / Branch / Return / Trap`。値(`ValueId`)は関数内で1回だけ定義。値を持つ `if` と `&&`/`||` の合流は、下げるときに作る隠しローカル(`%tN`、`temp`)に両方の腕が代入して合流ブロックで読む(`phi` は #27)。Unit/Neverの `if` は値を持たず、合流で `Unit` の値を作る。
4. **ゼロ除算はCFGの辺にする。** `a / b`・`a % b` は「左→右の評価 → `b == 0` を比較 → branch → 0なら `Trap` 終端 / そうでなければ除算命令」に展開する(評価順は評価器・VMと同じ)。`Binary` の `div`/`rem` は、直前の分岐が0でないと確かめた後にだけ置くので、命令自体はtrapしない。これで「除算は結果が未使用でも消さない」(設計書6節)が、`Trap` 終端が残ることとして見える(#27 の最適化は、この辺を保存する)。 追記(Issue #32、暫定): ゼロ除算以外のtrap(配列の範囲外 `LUMA-R003`)は、CFGの辺にせず、命令自身がtrapする(ADR 0034)。構造体の生成・フィールド参照はtrapしない(ADR 0035)。
5. **`Trap` 終端のバイトコードへの下げ方。** VMに `TRAP` 命令が無く、VM・Verifier・`.lbc` を変えない(性能・互換性の理由)。`Trap(division_by_zero, "/")` は「必ずtrapする除算 `1 / 0`(`%` なら `1 % 0`)+ `POP` + 自分自身へのJUMP」に下げる。VMが `LUMA-R001` を、Trapのバイト範囲(割り算全体)と演算子で報告する。後ろの `POP`/`JUMP` は、Verifierが関数の末尾を越えないと確かめるための形で、実行されない。`TRAP` 命令を足す案は、#27 以降で再検討できる。
6. **到達不能なブロックは作らない。** `return` の後や、`if` の両腕が `return` で終わるときの合流は、どこからも飛んでこないので、ブロックも値のIDも作らない(命令は捨て、BlockIdは最後に0から振り直す)。これは構築の一部で、最適化(到達不能ブロック削除)ではない。検証器は、到達不能なブロックを M002 で拒否する。
7. **MIRのバイトコードへの下げ方(非最適化)。** 値ごとに隠しslotを割り当て、各命令は `LOAD → 演算 → STORE` に展開する。仮引数はslot 0から。ブロックは並び順のまま1本の命令列にし、次のブロックへのjumpは省く。スタックはブロックの境界で必ず空。
8. **単一式プログラム。** `1 + 2 * 3 < 8` のような式だけのプログラムは、その式を本体とする `def main: <式の型>` として扱う(`luma hir`/`ir` では関数 `main`)。
9. **HIRで落とすもの。** 単項 `+` は値を変えないのでHIRに残さない。`elsif` はASTですでに `else` の中の `if`。ローカルは、型検査と同じく関数全体で名前ごとに1つ(同名の再代入は同じ `SymbolId`)。
10. **診断code**(`docs/diagnostics.md`): `LUMA-H001`(範囲外)、`LUMA-M001`〜`M008`(MIR検証。コンパイラの内部不変条件なので、利用者のプログラムの誤りでは起きないはずの診断)。

## 未決のまま残る点(推測で確定しない)
- 既定の `luma run` をHIR→MIR経路へ切り替える時期と、範囲外の構文(文字列・構造体・列挙型・配列・`defer`・`do`・ジェネリクス・`interface`)をMIRの命令にどう表すか(ヒープ値・GCルート・フラット化済みのメソッドの扱い)。
- `TRAP` 命令をバイトコードに足すか(判断5)。
- SSAの構築(支配木・phi)・基本最適化とその順序保存の検証は #27。
- 式プログラムでの `Unit` の表示が、AST経路(`()` を表示)と `--via mir`(何も表示しない)で異なる(`main` の戻り型の規則(ADR 0025)をMIR経路でも使うため)。

## 影響
- 追加: `lib/luma/{ids,hir,mir}.rb`、`lib/luma/hir/`、`lib/luma/mir/`、`lib/luma/cli/{ir_commands,compilation}.rb`(`cli.rb` から `run`/`compile` 関連を移動)、`examples/mir.lm`。
- 変更: `luma run` に `--via`、`luma hir`・`luma ir` を追加。既存の経路・VM・Verifier・`.lbc` は変えない。
- 教材: `docs/lessons/m8-hir-mir.md`。
