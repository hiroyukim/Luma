# ADR 0030: 文字列のMIR化 — ヒープ参照型・ヒープ命令・GCルート(Issue #31)

日付: 2026-12-25 / 状態: 承認済み(2026-12-25、luma-cycleが自動承認。ユーザー委任。性能: 固定ワークロード比1.00、examples比1.02)。根拠は設計書4節(IR境界)、6節(MIR、`may_trap`/`reads_state`/`writes_state`/`io`)、7節(ObjRefと即値の区別、ルート、gc-stress)、12節 M8、ADR 0012(文字列)・0014(ヒープ・GC)・0027(`未決のまま残る点`)・0028。

## 範囲
これまで `LUMA-H001` で拒否していた `String` を、HIR→MIR→(バイトコード→VM | MIRインタプリタ)の経路で扱う。あわせて、以降の配列・構造体・列挙型が共有する「ヒープ値(ObjRef)をMIRでどう表すか」「GCルートをどう保つか」を、文字列で1本縦に通して決める。
- 対象: 文字列リテラル(エスケープ済みの値)、`#{expr}` 補間(部分は `Int`/`Bool`/`Unit`/`String`)、`String` 型のローカル・仮引数・戻り値・`if` の合流・`while` 内の再代入、組込み `bytesize(s)`/`scalar_count(s)`(ADR 0012の「現バイトコードで対応済み」のうちBytesを使わないもの)。式プログラムの値が `String` でもよい。
- 範囲外(`LUMA-H001` のまま): `Bytes`(型・`to_bytes`・`byte_length`・`byte_array`)、Hostを使う組込み(`open_resource` など)、`Array`・構造体・列挙型・`defer`・`do`・ジェネリクス・`module`/`require`・`interface`。バイトコードVM・Verifier・`.lbc`・`TRAP` 命令は変えない。

## 暫定判断(目立たせる)
### 1. ヒープ参照型の表し方(案あり)
- **採用案A**: 型表(`HIR::TypeTable`)に `String = t4` を足し、`heap_ref?(type)` で即値型と区別する。`Int=t0 Bool=t1 Unit=t2 Never=t3` のIDは変えない。観察出力(`luma hir`/`luma ir`)では `Ref[String]` と表示する(`display_name`)。型表の実体は `String` だが、MIR上の値は**ObjRefを指す参照**で、`Int`/`Bool`/`Unit` の即値と混ぜない(設計書7節)。
- 案B: 型構築子 `Ref[T]` を型表に持つ(`Ref[String]`、将来 `Ref[Array[Int]]`・`Ref[Point]`)。配列・構造体は型が動的に増えるので、いずれ必要になる。ただし今は `String` 1つで、型表を動的にする根拠が無い。配列のIssueで型表を拡張するとき、`heap_ref?` の判定(今は固定の名前集合)を型構築子に置き換えればよく、MIR命令・検証器の規則は変わらない。
- 案C: 全ての値を参照(ボックス化)にする。即値との区別が消え、設計書7節に反するので不採用。

### 2. ヒープ命令(案あり)
追加する命令は4つ。いずれも結果は新しい値(`ValueId`)で、SSAでも可変ローカル形式でも同じ。
| 命令 | 意味 | バイトコード |
|---|---|---|
| `NewString(value)` | 実行のたびに新しい `Ref[String]` を割り当てる(リテラル) | `CONST 文字列定数`(VMが実行時に割当て) |
| `Concat(parts)` | 左から右に評価済みの `Ref[String]` 1個以上を連結して新しい `Ref[String]` | 各部分を `LOAD_LOCAL` → `CONCAT n` |
| `ToS(source)` | `Int`/`Bool`/`Unit` の表示変換(`Ref[String]` には使わない: 補間のloweringが省く) | `LOAD_LOCAL` → `TO_S` |
| `StrMeasure(op, source)` | `:bytesize`/`:scalar_count`。即値 `Int` を返す | `STR_BYTESIZE`/`STR_SCALARS` |
- 評価順は仕様どおり左から右。補間は「部分を1つずつ評価(String以外は直後に `ToS`)→ 全部評価し終えてから `Concat`」で、ゼロ除算などのtrapは評価器・VMと同じ位置で起きる。
- 案(不採用): 汎用の `Builtin(name, args)` 1命令にまとめる。命令ごとの副作用分類(第4節)とMIR検証が名前の文字列検査になり、分類表を忘れる誤りを型で防げなくなる。ヒープ命令が増えるたびに表を更新する運用の方を取る。
- 案(不採用): `Const` に文字列を載せて定数表で共有する。VMは `CONST` が実行時に毎回割り当てる(同じリテラルでも別オブジェクト)ので、MIRの `Const`(即値)と区別して `NewString` にした。`Const` は即値型だけ(下のM013)。
- MIRの `if` で値を持つものは、`Int`/`Bool` と同じく隠しローカル(SSAではphi)で合流する。`Ref[String]` のphiは、入力の型が全て同じ `Ref[String]` であることで検査する(M008)。

### 3. MIR型検証(`LUMA-M013` を追加)
- **M013**(Ref型と即値型の取り違え): `Const` の型がRef型、`Unary`/`Binary` のオペランドがRef型、`NewString`/`Concat`/`ToS` の結果型が `Ref[String]` でない、`Concat` の部分が `Ref[String]` でない、`StrMeasure` の入力が `Ref[String]` でない・結果が `Int` でない。
- 値の型の不一致(代入先、呼出しの引数、`return`、phiの入力、`branch` の条件)は従来どおり **M008**(`TypeId` の等しさで検査するので、Ref型にもそのまま効く)。
- 案(不採用): M008に統合する。「型は同じなのに種類(即値かヒープか)を取り違えた」と「型が違う」を区別でき、検証器の失敗から原因を読み取りやすいので、別codeにした。診断codeの追加はこれ1つ。
- これまで未検査だった `Unary`/`Binary` のオペランドも、Ref型を拒否するようになった(`Int` の演算の入力に参照が来ない)。

### 4. 最適化の副作用分類と、割当ての削除可否
`lib/luma/mir/optimizer/effects.rb` の分類表(`Optimizer::Effects::TABLE`)に、命令の種類ごとに `may_trap / reads_state / writes_state / io / allocates` と、定数畳み込み可否を持つ。`dead-code`・`const-fold` はこの表だけを見て判断する。表に無い命令は `KeyError`(分類し忘れたまま最適化されない)。
| 命令 | may_trap | reads_state | writes_state | io | allocates | 畳める |
|---|---|---|---|---|---|---|
| Const / Phi / Param | - | - | - | - | - | - |
| Unary / Binary(div・rem以外) | - | - | - | - | - | 定数入力のとき |
| Binary の div / rem | **はい** | - | - | - | - | 除数が0でない定数のとき |
| LoadLocal | - | はい(ローカル) | - | - | - | - |
| StoreLocal | - | - | **はい** | - | - | - |
| Call | **はい** | はい | **はい** | はい | はい | - |
| NewString / Concat / ToS | - | - | - | - | **はい** | **畳まない** |
| StrMeasure | - | - | - | - | - | **畳まない** |
- `removable?`(結果が未使用なら消せる) = `!may_trap && !writes_state && !io`。
- **割当て(NewString・Concat・ToS)は、結果が未使用なら消してよい**(暫定判断)。理由: (a)trapしない(メモリ上限によるtrapは仕様に無い)、(b)状態もHostも書かない、(c)文字列は不変で、言語に参照比較・`==` が無く、割当てを言語から観察する手段が無い。消して変わるのはGC統計(割当て数・回収回数)だけ。値・trap・出力の保存(CLAUDE.md 第7節)は守られる。「割当て数を一定に保つ」という性質が要るなら、`allocates` で別に止められる(この表で `removable?` に `allocates` を足すだけ)。
- **StrMeasure は reads_state ではない**(文字列は不変。参照そのものはオペランドの値として渡る)。可変ヒープ(配列の要素書込み)を導入するIssueでは、読み取り命令を `reads_state` にし、書込み命令を `writes_state` にして順序を保つ(この表を拡張する)。
- `NewString` を `Const` と同じに扱わない(同じ値の `NewString` を1つにまとめる共通部分式除去はしない): 同一性が観察できないので理論上は可能だが、今回は割当ての数を変えない方を選ぶ(最適化の範囲を広げない)。
- 定数畳み込みは `StrMeasure(NewString "abc")` を `const 3` に畳まない(分類表で畳めないとした)。実装の範囲を広げない暫定。
- `Call` は呼び先の副作用が分からないので全て起こりうるとして、未使用でも消さない(ADR 0028のまま)。文字列を返す関数の未使用の呼出しも残る。

### 5. GCルートの表し方(案あり)
自作Heap(ADR 0014)を使い、MIR経路でもObjRefをRubyの値のまま持たない。
- **バイトコード経路(MIR→バイトコード→VM)**: 値(`ValueId`)ごとに隠しslotを割り当てる(ADR 0027 判断7)ので、`Ref[String]` の値もslotに入る。slotはフレームのローカルで、VMの `each_gc_root` がすでにフレームのローカルをルートにしている(ADR 0014)。したがってMIR→バイトコードの下げ方はルートについて追加の仕組みを持たない。割当てを伴う命令(`CONST`・`CONCAT`・`TO_S`)は、オペランドを値スタックに載せたまま(さらにslotにも残して)割り当てる。VM・Verifierは変えない。
- **MIRインタプリタ**: `Interpreter` が `Heap` のルート供給元(`each_gc_root`)になり、**実行中の全フレームの値環境(ValueId→値)とローカル(SymbolId→値)**をルートとして返す。値は定義された時点でルートに入るので、まだ変数に入っていない一時値(補間の部分など)も、使い終わる(同じ値環境が破棄される=関数から戻る)まで回収されない。割当ての前に回収するHeap(ADR 0014)と合わせて、新しい値は回収されない。呼出しの引数は呼出し元の値環境と呼び先のローカルにある。戻り値は、呼び先のフレームを捨てて呼び出し元の値環境へ入れるまでの間に割当てが無いので、ルート漏れにならない。結果の値は `Heap#materialize` でRubyの文字列へ戻す(ObjRefは外へ漏れない)。
- **案(不採用)**: 生存解析で、使い終わった値をルートから外す(精密なルート)。長い関数で一時値が解放されるのが遅くなる欠点があるが、値環境は同じ `ValueId` を再代入(ループの周回)すれば置き換わるので、ループ中のガベージは増え続けない。精密化は将来(配列・大きい構造体のとき)に回す。
- **案(不採用)**: 命令ごとに `with_temp_roots` で包む。値環境全体をルートにすれば不要で、Host一時値のための仕組みを命令実行の全てに入れる理由が無い。
- **Hostの一時値**: 現在のMIR命令はHostを呼ばない(Hostを使う組込みは範囲外)。将来、Hostが返す `String` 等を値にするMIR命令を足すときは、(1)Hostの結果を `Heap#with_temp_roots` の間に値環境(またはslot)へ入れてからブロックを抜ける、(2)次の割当てより前に値環境へ入れる、を守る(設計書7節)。Host一時ルートは、命令の中で完結する。
- 検査: gc-stress(毎割当てで回収)で全文字列プログラムの値・trapが変わらないこと、割当ての途中で、まだ使う一時値が生きていること(回収後の生存数 `[0, 1, 2]`)、ルート登録を外すと `DanglingRef` になること(手で確認)。

### 6. 差分テストと経路
- 参照評価器・AST経路VM・MIR(バイトコード/インタプリタ)・SSA・最適化(同じく2経路)で、値とtrap(code・メッセージ・Span)を比べる。ランダムは固定seed。
- `luma run --via mir-interp|ssa-interp|opt-interp` は、`--gc-stress` と `--gc-stats` に対応した(ADR 0027 判断2の「`--gc-*` を使わない」を、MIRインタプリタが自作Heapを持つようになったので変更)。`--trace` は引き続き使わない(バイトコードを介さない)。
- 式プログラムの値が `String` のとき、`luma run` は文字列をそのまま表示する(ADR 0012・0027の規則のまま)。`def main` の戻り型は `Int`(T012のまま)。

## 受け入れ条件との対応
| 受け入れ条件 | 満たし方 |
|---|---|
| ADR 0030(参照型・命令・M0xx・GCルート・Host一時値) | 本ADR |
| HIR・MIRのlowering(文字列だけ、他はH001) | `HIR::Interp`/`BuiltinCall`/`Const(String)`、`MIR::Lowering::HeapValues`。`Bytes` と他の組込みは H001 |
| 最適化器の分類表(dead-code・const-fold) | `Optimizer::Effects` |
| SSA・検証器(M009〜M012)がRef型でも通る、Ref型のphi | `check_phi_types`(M008)。`if` の合流は隠しローカル→phi |
| `luma hir`/`luma ir`/`luma run --via ...` と差分テスト | `IrCommands`、`test/unit/mir_string_differential_m8_test.rb` |
| gc-stress と、ルート漏れの回帰テスト | `test/unit/mir_string_gc_m8_test.rb` |
| 例・診断・教材 | `examples/mir_string.lm`、`docs/diagnostics.md`(M013)、`docs/lessons/m8-heap-mir.md` |

## 未実装・制約
- `Bytes`・Hostを使う組込み・`Array`・構造体・列挙型は未対応(H001)。型表は固定(案Bへの拡張は配列のIssueで)。
- 文字列の `==`・連結演算子・添字は言語に無い(ADR 0012)ので、MIRにも無い。
- ルートは保守的(値環境全体)。長時間動く関数で一時値の解放が遅れうる。
- 最適化: 割当ての共通部分式除去・文字列定数の畳み込みは未実施。既定の `luma run` は従来のAST→バイトコード経路のまま(ADR 0027)。
- 性能(固定ワークロード比)は未測定。

## 影響
- 追加: `lib/luma/mir/{lowering_heap,interpreter_heap}.rb`、`lib/luma/mir/optimizer/effects.rb`、`examples/mir_string.lm`、`docs/lessons/m8-heap-mir.md`。
- 変更: `HIR::TypeTable`(`String=t4`、`heap_ref?`、`display_name`)、HIR/MIRの命令と表示、MIR検証器(M013)、MIRインタプリタ(Heapとルート)、`BytecodeGen`、`DeadCode`・`ConstFold`(分類表を参照)、`IrCommands`(`mir-interp` の `--gc-*`)。既存テスト4件の期待(型表の表示、文字列がH001だった例)を、仕様の変更(文字列を対応)に合わせて更新した。
- バイトコードVM・Verifier・`.lbc`・既存の診断code(M013以外)は変えない。
