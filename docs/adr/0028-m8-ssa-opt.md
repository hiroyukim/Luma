# ADR 0028: SSA構築・検証器・基本最適化(Issue #27)

日付: 2026-12-25 / 状態: 承認済み(2026-12-25、luma-cycleが自動承認。ユーザー委任)。根拠は設計書6節(MIR・SSA・最適化の順序・may_trap)、13節(差分テスト)、12節(M8)、CLAUDE.md 第7節。前提は [ADR 0027](0027-m8-hir-mir.md)(MIR/CFG)。

## 範囲
Issue #26 と同じMIR対象範囲(Int/Bool/Unit・ローカル・if/while・関数・trap)で、受け入れ条件6項目をすべて縦に実装する。範囲外の構文は、MIRに入る前に `LUMA-H001` で拒否される(ADR 0027)。e-graphはM9(範囲外)。

## 受け入れ条件との対応
| 受け入れ条件 | 満たし方 |
|---|---|
| 支配関係・支配辺境・phi挿入・名前変更 | `MIR::Dominance`(idom・支配木・支配辺境)、`MIR::SSABuilder`(phi挿入=pruned SSA、名前変更)。第2・3節 |
| SSA検証器(一意定義・支配・phi前任対応) | `MIR::Verifier` が `Function#form == :ssa` を検査(M005・M009〜M012、M004)。第4節 |
| 定数畳み込み→到達不能削除→コピー伝播→不要計算削除 | `MIR::Optimizer`(const-fold / unreachable-blocks / merge-blocks / copy-propagation / dead-code)。第6節 |
| 未使用の除算を削除しない | div/rem・Callは「消せない命令」。第6節 |
| 最適化ログ(pass名・前後・理由) | `Optimizer::LogEntry`、`luma ir --opt`。第7節 |
| 参照/非最適化/最適化で値とtrap一致(固定seed・燃料) | `test/unit/ssa_differential_m8_test.rb`。第8節 |

## 暫定判断(目立たせる)
1. **SSA形式は `Function#form`(`:locals` | `:ssa`)で区別する。** MIRの型を2系統に分けず、同じ命令・終端・`Block`・`Function`を使う。`Function.new` は `form:` を省略すると `:locals`(既存のコード・テストを変えない)。検証器は形式ごとに検査を切り替える。
2. **支配関係。** 直近支配ノードは Cooper・Harvey・Kennedy の反復法(逆後順)、支配辺境は「2つ以上の前任を持つ合流点から、各前任が idom まで登る」方法。深さ優先の走査は明示的なスタックで行い、Rubyの再帰に依存しない。
3. **SSAの形。**
   - 追加命令: `Phi(dest, type, sources, span)`(`sources` は 前任の `BlockId` → 値。ブロック先頭だけ、entryには置かない)、`Param(dest, type, local, span)`(entry先頭。仮引数の初期値を値にする)。SSAでは `LoadLocal`/`StoreLocal` は無い。`Function#locals` は仮引数だけ残る。
   - **pruned SSA**: ローカルが合流点の入口で生きている(後で読まれる)ときだけphiを置く(逆向き生存解析)。使われない値のphiを作らない。
   - 名前変更は支配木の深さ優先。`LoadLocal` は現在の値に置き換わって消える(コピー伝播を兼ねる)。`StoreLocal` は消えてスタックに値を積む。
   - 値のIDは、構築の最後にブロック順・命令順の0からの連番に振り直す(`luma ir` と `luma ir --ssa` を見比べやすくする)。phiはブロック先頭に、ローカルの `SymbolId` 順で並ぶ。
4. **検証器の診断code(`docs/diagnostics.md`)。** 既存の M004(未定義値の使用)・M005(二重定義)・M007・M008 を再利用し、新規に **M009**(形式に合わない命令: SSAに LoadLocal/StoreLocal、可変ローカル形式に Phi/Param)、**M010**(phiの入力が前任ブロックとちょうど1対1でない)、**M011**(phiがブロック先頭にない・entryにある)、**M012**(使用が定義に支配されていない。同じブロックでは定義が先。phiの入力は前任ブロックの出口での使用)を足す。SSA形式では M004 の「全経路で定義済み」解析の代わりに支配関係で検査する(一意定義のSSAでは同値)。
5. **phiの除去(VM・バイトコードへ)。** 値ごとに隠しslotを持つ非最適化の下げ方(ADR 0027 判断7)のまま、phiは辺上のコピーにする。コピーは前任ブロックの末尾(jumpの直前)に置き、スタックVMなので「全入力をLOADしてから逆順にSTORE」して**並列コピー**にする(phi同士が互いを参照する入れ替え・失われたコピーで壊れない)。後続が2つのブロック(branch)からphiを持つ合流ブロックへの辺(critical edge)は、`MIR::CriticalEdges.split` で空の中継ブロックを挟んでから下げる(phiのキーも付け替える)。`BytecodeGen` が内部で行うので、出力のMIRには現れない。なお `Lowering` はbranchの先を必ず新しいブロックにするので、実プログラムではcritical edgeは起きない(手で組んだSSAでテスト)。then と else が同じブロックのbranchは、分割の対象外(`Lowering`も最適化も作らない)。スロットの共有(レジスタ割付・コピーの省略)はしない。
6. **最適化の順序と規則**(1ラウンド=この順。変化が無くなるまで、最大10ラウンド=燃料。打ち切ったらログに `round-limit` を残す)。各ラウンドの後にSSA検証器を通す。
   - `const-fold`: 定数だけが入力の Unary/Binary を Const にする。div/rem は**除数が0でない定数**のときだけ畳む(0は畳まない)。条件が定数の Branch は Jump にし、通らなくなった辺のphi入力を消す。
   - `unreachable-blocks`: entryから辿れないブロックを消し、phiから入力を取り除く。
   - `merge-blocks`(**Issue本文に無い追加**): `A: jump B` でBの前任がAだけなら併合する。分岐を畳むと直線の連鎖が残り、出力が読みにくいため。意味は変えない。
   - `copy-propagation`: 入力が全て同じ値(自分自身を除く)のphiを、その値の別名にして消す。
   - `dead-code`: 結果が使われない純粋な命令(Const・Unary・Phi・Param・div/rem以外のBinary)を、印付け・掃除で消す。**消さない**のは div/rem(may_trap)と Call(再帰・ゼロ除算・無限ループ・将来のIOがあり得る)。除数が定数でも、命令の種類で決め、「安全に見える」推論で消さない(CLAUDE.md 第7節)。0判定の分岐とTrap終端は、条件が定数に畳めない限り残る。
   - 評価順・副作用・trapの保存: 畳むのはtrapしない演算だけ。Trap終端は消えるのではなく、除数が定数0と分かれば分岐が畳まれて**必ず通る辺**になり、Span・演算子もそのまま。
7. **最適化ログ**(設計書6節): 1件 = `LogEntry(pass, function, rule, before, after, reason)`。before/afterは `luma ir` と同じ書式の文字列(削除は after が nil で `(removed)`)。`luma ir --opt` は、最適化後のMIRに続けて `optimization log:` を stdout に出す。reason は前提(例: 「全ての入力が定数。結果はtrapしない」)を書く。設計書6節の「適用した規則・前提・打切り理由」を、rule・reason・`round-limit` で表す。
8. **差分テスト。** 参照評価器・AST経路のVM・MIR(VM/インタプリタ)・SSA(VM/インタプリタ)・最適化後(VM/インタプリタ)の8経路で、値とtrap(code・メッセージ・Span)を比べる。固定seedのランダムプログラム(直線のもの・ループ+入れ替え+if)を含む。MIRインタプリタに燃料(実行する命令・終端の数の上限、`Interpreter::OutOfFuel`)を付け、無限ループは失敗にする。ランダム比較は正しさの証明ではない。
9. **CLI。** `luma ir <src> --ssa`(SSA形式を表示)、`luma ir <src> --opt`(SSA構築+最適化。両方指定なら `--opt`)。`luma run <src> --via ssa|ssa-interp|opt|opt-interp`(バイトコード→VM / MIRインタプリタ)。既定の `luma run`・`luma ir` は変えない。`luma hir` に `--ssa` は付けられない。

## 未決・今回やらないこと(推測で確定しない)
- 呼出しの削除(関数が純粋で停止すると分かる解析)、関数をまたぐ最適化、GVN・部分冗長性除去・ループ最適化・phiの共有スロット割付(レジスタ割付)。e-graph はM9。
- 配列・構造体など、将来の型の may_trap / reads_state / writes_state / io の分類(設計書6節)。今回の範囲は div/rem と Call だけが「消さない」。
- `TRAP` 命令をバイトコードに足すか(ADR 0027 判断5と同じ)。
- 既定の `luma run` をSSA・最適化経路へ切り替える時期。
- 速度の改善の主張。最適化で命令数は減るが、実行時間は計測していない。

## 影響
- 追加: `lib/luma/mir/{operands,dominance,critical_edges,ssa_builder,ssa_rename,ssa_liveness,optimizer,verifier_ssa,verifier_flow}.rb`、`lib/luma/mir/optimizer/*`、`examples/opt.lm`、`docs/lessons/m8-ssa-opt.md`。
- 変更: `MIR::Function` に `form`、命令に `Phi`/`Param`、`Verifier`(SSA)、`Printer`(phi・param・`[ssa]`)、`Interpreter`(phi・燃料)、`BytecodeGen`(辺上のコピー)、CLI(`--ssa`/`--opt`/`--via`)。既存のバイトコード・VM・Verifier(バイトコード)・`.lbc` は変えない。
