# ADR 0052: `do` ブロックと最小閉包のMIR化(Issue #40)

日付: 2026-12-25 / 状態: 承認済み(2026-12-25、luma-cycleが自動承認。ユーザー委任。性能: 固定ワークロード比1.00、examples比1.04。閉包の表現とGCルートの扱いは案が無かった部分を最小で保守的に置いた暫定判断として決定)。根拠は設計書(compiler_blueprint)3節(doブロック・非局所returnを導入しない)・6節(MIR・副作用の分類)・12節 M7/M8、ADR 0021(doブロックと最小閉包)、0027(HIR/MIR)、0028(SSA・最適化)、0033(配列。`each` はdoのためH001だった)、0048(`defer` のMIR化)。

## 範囲
HIR→MIR→(バイトコード→VM | MIRインタプリタ)の経路で、`do ... end` ブロックと、それを受ける関数(関数型の末尾の仮引数 `f: (Int) -> Int`、本体の `f(x)`)、配列の `each` を扱う。これまで `LUMA-H001` だった。
- 範囲外(`LUMA-H001` のまま): Host出力の組込み(`host_write_line` など)・`Std::IO/FS`・`Bytes`・型パラメータ制約・ジェネリックな構造体など、他のIssueの拒否項目。ブロックの中の `return`/`try`/`defer` は型検査が先に拒否する(T042・T020・T041)。
- 変えないもの: 参照評価器・AST経路のコード生成・バイトコードVM・Verifier・`.lbc`(既存の `MAKE_BLOCK`・`BLOCK_END`・`CALL_BLOCK`・`ARRAY_LEN` を使う。命令は足さない)・型検査・`lib/luma/mir/egraph/`。
- ジェネリックな関数へのブロックは、型検査が単相化した実体(`times[Int]`)を下げるので、特別な拒否はしない(ADR 0044)。

## 暫定判断(目立たせる)
### 1. 閉包の値は「本体の関数 + 作ったフレーム」で、ヒープの値ではない
- MIRの値種は、型 `Fn[引数の型..., 戻り型]`(`HIR::TypeTable` が型の記号から割り当てる。`heap_ref?` は偽)。値は `MakeBlock(dest, type, callee, name)` が作る。
- 本体は**別のMIR関数**(`block_body: true`。`defer_body` と並ぶ)。名前は `<関数名>$block<N>`。仮引数はブロック引数、戻り型は関数型の戻り型。`Call` では呼べず(M021)、`MakeBlock` だけが閉包にする。
- 実行時の閉包は、MIRインタプリタでは `Closure(本体の関数, 作ったフレームのローカル)`、VMでは既存の `Closure(入口, フレーム)`。RubyのProc/Methodは使わない。
- 第2級(ADR 0021 7): 閉包は、呼出しの末尾の引数として渡し、受ける関数の仮引数から `CallBlock` で呼ぶだけ。保存・返却・配列への格納は型検査が拒否する(T043)。したがって、閉包が呼ばれている間、作ったフレームは必ず生きている(非局所returnが無いので、作った関数は閉包の呼出しが終わるまで戻らない)。

### 2. 環境のキャプチャは「作ったフレームのローカルの共有」(値の写しではない)
ADR 0021 の判断2(ブロックは作った関数のローカルを読み書きし、ブロックが終わっても代入が残る)をMIRにそのまま写す。
- HIR `DoBlock(params, captures, locals, body, type, span)`: `captures` は外側にすでにあり、本体が読み書きするローカル(宣言順)、`locals` は引数と、本体で初めて作った名前(ブロックの外へ出ない)。外側の関数の `locals` には載らない。外で後から作った同名の名前は別のローカル(型も違ってよい)。
- MIR本体関数の `captures` は、その外側のローカルのSymbolId。本体関数の `locals` にも同じLocalを持つ。**本体の `LoadLocal`/`StoreLocal` は、captures なら作ったフレームのローカルそのもの**を読み書きし、それ以外は本体のフレームのローカルを読み書きする。入れ子のブロックは、内側の本体の captures が外側の本体の captures(または本体のローカル)を指す連鎖で、外側のフレームまで届く。
- MIRインタプリタ: 本体のフレームのローカルは `BlockLocals`(captures は作ったフレームのローカルへ委譲、それ以外は自分のHash)。
- バイトコード: 本体は、`MakeBlock` の位置に `MAKE_BLOCK` … `BLOCK_END` の領域として**展開**する(`MakeBlock` ごとに1回。deferの本体と同じ方式、ADR 0048 5)。captures は作った関数のslotをそのまま指し、引数・本体だけのローカル・値は作った関数のslotの続きに割り当てる。本体の先頭が引数を `STORE_LOCAL`、本体の `Return` は値を積んで `BLOCK_END` へ jump。`BLOCK_END` の次で、閉包がスタックに残るので `STORE_LOCAL`(値のslot)で受ける。ブロック型表(`block_types`)は使った関数型を現れた順に並べる。

### 3. GCルート(CLAUDE.md 第7節)
- 閉包は別のルートを持たない。作ったフレームは、閉包を受けた関数の呼出しの間ずっと `@frames`(MIRインタプリタ)/VMのフレームにあり、そのローカル(捕捉した文字列・配列・ブロックが代入した値)が既にルートである。閉包の値自体は ObjRef でないので、ヒープはたどらない。
- 本体のフレームのローカルは、本体自身の分(`own`)だけをルートとして供給する(共有分は作ったフレームが供給する)。引数・本体の値環境も、動いている間はルート。
- 根拠となる回帰テスト: `mir_block_gc_m8_test.rb`(gc-stress。捕捉した文字列・ブロックが外側のローカルへ代入した文字列・配列の配列・`each` の要素。実行後に一時ルートが残らず、全て回収できる)。
- **未決(タスク・チャネル)**: 閉包をタスクへ渡す(M10)ときの所有者・コピー境界は、第2級のままなので、この範囲では発生しない。

### 4. MIRの命令と検証
- 追加する命令: `MakeBlock(dest, type, callee, name)`、`CallBlock(dest, type, closure, arguments)`、`ArrayLen(dest, type, array)`(`each` の反復だけが使う内部の命令。公開メソッドは足さない)。`Function` に `block_body`・`captures` を足す。
- `each` は、MIRで次のループに展開する: 配列と閉包を評価 → 添字の隠しローカルを0 → `添字 < ArrayLen` を毎反復読む → `ArrayGet` → `CallBlock` → 添字+1。ブロックが `push` すれば増えた分まで回る(評価器・VMと同じ)。
- 検証(`docs/diagnostics.md`): M019(`MakeBlock` の呼出し先が block 本体でない・結果の型が本体の仮引数と戻り型から決まる関数型と違う)、M020(`CallBlock` の閉包が関数型でない・引数の個数/型・結果の型が合わない)、M021(block本体を `Call` で呼ぶ・defer本体と兼ねる・captures が本体のローカルに無い)。`ArrayLen` は配列でない対象を M013、結果が Int でないのを M008。

### 5. SSA・最適化(ADR 0028・0030 4節)
- ブロックと共有するローカルは、SSAの値にできない(ブロックの呼出しの中で書き換わる)。**`SharedLocals`** = 関数の captures + その関数が作るブロックの captures は、SSAでも `LoadLocal`/`StoreLocal` のまま残す(phiを置かず、仮引数ならParamも作らない。初期値はフレームに入っている)。SSA形式の関数の `locals` は「仮引数 + 共有ローカル」になる。検証器は SSA形式でも共有ローカルの読み書きだけ許し、それ以外の `LoadLocal`/`StoreLocal` は従来どおり M009。
- 最適化の分類(Effects表): `CallBlock` は `Call` と同じ(may_trap/reads/writes/io。消さず、動かさない)。`MakeBlock` は割当てだけ(未使用なら消せる)。`ArrayLen` は状態を読むだけ。共有ローカルの `StoreLocal` は消さず、`LoadLocal` は定数に畳まれない(畳み込み・コピー伝播・死んだコードの削除は、メモリの命令を値として扱わない)。ブロックの中の除算のTrap終端も、本体の関数に残る。

### 6. 呼出しの深さ
`CallBlock` はフレームを1つ増やし、関数の呼出しと同じ上限(R002)を超えるとtrap(位置は呼出し式。`each` は `each` の呼出し)。評価器・VM・MIRインタプリタで同じ数え方。

## 受け入れ条件との対応
| 受け入れ条件 | 満たし方 |
|---|---|
| 閉包の値の表現(MIRの値種・環境のキャプチャ)をADRで決める。Proc/Methodを使わない | 本ADR 1・2 |
| ブロック付きメソッド(`each` 等)を下げる。非局所returnなし | 本ADR 4。`mir_block_lowering_m8_test.rb`・`hir_block_m8_test.rb` |
| キャプチャした環境がGCルート(gc-stress回帰) | 本ADR 3。`mir_block_gc_m8_test.rb` |
| MIR検証器・SSA・最適化器の分類を通る | 本ADR 4・5。`mir_block_verifier_m8_test.rb`・`mir_block_ssa_optimizer_m8_test.rb` |
| `--via` 各経路が評価器・AST経路VMと値・trapで一致(固定seed) | `mir_block_differential_m8_test.rb`・`ir_block_cli_m8_test.rb` |
| 範囲外は引き続き H001 | `hir_block_m8_test.rb`(ブロックの中のHost出力)・`ir_block_cli_m8_test.rb` |

## 未実装・制約(推測で確定しない)
- 閉包を値として保存・返却・配列へ格納すること(第2級のまま。ADR 0021)。複数のブロック引数。
- ブロックの本体は、`MakeBlock` ごとに命令列へ展開する。ループの中のブロックも1回の展開で、反復ごとに閉包の値を作る(最適化・インライン化は未着手)。
- 共有ローカルはメモリに残るので、ブロックを使う関数ではその分の最適化が効かない(畳み込み・phi化されない)。性能は未測定。
- タスク(M10)へ閉包を渡す規則は未決。
- 既定の `luma run` は従来のAST経路のまま(ADR 0027)。

## 影響
- 追加: `HIR::DoBlock`・`BlockCall`・`Each`・`lib/luma/hir/lowering_blocks.rb`、`MIR::MakeBlock`・`CallBlock`・`ArrayLen`・`SharedLocals`・`lib/luma/mir/{block_instructions,lowering_closures,verifier_blocks,printer_blocks,interpreter_blocks,bytecode_blocks}.rb`、`docs/lessons/m8-blocks.md`、テスト。
- 変更: `HIR::TypeTable`(関数型の割当て)、`MIR::Function`(`block_body`・`captures`)、`HIR::ExposedReads`(ブロックの扱い)、SSA構築(共有ローカル)、`BytecodeGen`(領域の展開・ブロック型表)、既存のH001拒否テスト(`each`・doブロック)は、受け入れ条件の変更として、MIR化後の検査へ置き換えた。
