# ADR 0033: 配列のMIR化 — 型表・ヒープ命令・検証・GCルート(Issue #32)

日付: 2026-12-25 / 状態: 承認済み(2026-12-25、luma-cycleが自動承認。ユーザー委任)。根拠は設計書4節(IR境界)、6節(MIR、`may_trap`/`reads_state`/`writes_state`/`io`)、7節(ObjRefと即値の区別、ルート、gc-stress)、12節 M8、ADR 0014(ヒープ・GC)・0017(配列)・0027・0028・0030(文字列のMIR化。本ADRはその方針に従う)。

## 範囲
これまで `LUMA-H001` で拒否していた `Array[T]` を、HIR→MIR→(バイトコード→VM | MIRインタプリタ)の経路で扱う。
- 対象: 配列リテラル `[e1, ...]`(空配列は型付きローカル宣言 `xs: Array[Int] = []` のとき)、添字の読み `xs[i]`、`xs.push(v)`、`xs.set(i, v)`、`Array[T]` 型のローカル・仮引数・戻り値・`if` の合流・`while` 内の再代入、入れ子の配列。要素型 `T` は `Int`/`Bool`/`Unit`/`String`/`Array[...]`。式プログラムの値が配列でもよい。
- 範囲外(`LUMA-H001` のまま): 要素が `Bytes`・構造体・列挙型の配列(追記 #33: 構造体の要素は、構造体を型表に載せたADR 0035で対象に改めた)、`each` などのブロック付きメソッド(`do`)、`byte_array` を含むBytes系・Host系の組込み、ジェネリクス・`module`/`require`・`interface`・`defer`。バイトコードVM・Verifier・`.lbc`・`TRAP` 命令は変えない。
- **長さ**: 言語に配列の長さを返すAPIは無い(ADR 0017「未実装」)。VMの `ARRAY_LEN` は `each`(`do` ブロック、範囲外)の反復だけが使う。したがってMIRに長さ命令は作らない(受け入れ条件の「長さ」は、現バイトコードの言語から到達できる操作に無いので対象外。報告で明示)。

## 暫定判断(目立たせる)
### 1. 型表に配列型を足す(ADR 0030 案Bの採用)
ADR 0030は「配列のIssueで型表を拡張する」と予告していた。固定の名前集合ではなく、**型の記号 `Array[T]`(ADR 0017の `Types` の規則)をそのまま型表の名前として動的に割り当てる**。
- `HIR::TypeTable` に、`Int=t0 Bool=t1 Unit=t2 Never=t3 String=t4` の後ろへ、HIRへ下げる途中で最初に現れた順に `t5...` を割り当てる。入れ子は要素の型が先(`Array[Int]` → `Array[Array[Int]]`)。要素の型が表に無い配列(`Array[Bytes]`・構造体など)は `id_of` が `nil` を返し、HIRが `LUMA-H001` で拒否する。
- `heap_ref?` は `String` と配列型で真。`element_of(id)` で要素型のIDを引ける。観察出力は `Ref[Array[Int]]`(`display_name`)。型表の実体は名前の記号で、MIR上の値は**ObjRefを指す参照**(即値と混ぜない。設計書7節)。
- 案(不採用): 型構築子 `Ref[T]` を新しいデータ型として持つ。今の型は記号1つで足り、型検査・コード生成・Verifierが共有する記号(`Types`)とそのまま対応するので、バイトコードの配列型表への下げ(第5節)も名前の写しで済む。
- 不変条件: 型表は、HIRのloweringの間だけ伸びる(MIR以降は読むだけ。`element_of` は既に表にある型しか引かない)。

### 2. MIR命令(4つ。いずれも結果は新しい値 `ValueId`)
| 命令 | 意味 | バイトコード |
|---|---|---|
| `NewArray(elements)` | 左から右に評価済みの要素から、実行のたびに新しい `Ref[Array[T]]` を割り当てる(空配列は要素なし) | 要素を `LOAD_LOCAL` → `NEW_ARRAY [型表の添字, n]` |
| `ArrayGet(array, index)` | 要素を返す(型は要素型)。範囲外はこの命令がtrap | `INDEX_GET` |
| `ArrayPush(array, value)` | 末尾に追加。結果はUnit | `ARRAY_PUSH` |
| `ArraySet(array, index, value)` | 置換。範囲外はこの命令がtrap。結果はUnit | `ARRAY_SET` |
- push/set の結果はUnitの値(`dest`)にする(VMの命令がUnitを積むのと同じ。`StoreLocal` のように `dest` なしにはしない)。HIRの `ArrayPush`/`ArraySet` の値もUnit。
- 評価順は評価器・VMと同じ: 対象 → 添字 → 値を左から右に評価し、**すべて評価し終えてから**命令が範囲を検査する(ADR 0017)。リテラルは要素を先頭から順に評価し、その後で割り当てる。
- 配列は**参照で共有される可変オブジェクト**(ADR 0017)。SSAでも値は参照なので、`ArrayPush`/`ArraySet` の効果は、同じObjRefを持つ全ての値から見える。SSAの値(ValueId)としては不変のまま、効果は命令の順序(第4節の `writes_state`)で保つ。
- `if` の合流(隠しローカル→phi)は文字列と同じ。`Ref[Array[T]]` のphiは、入力の型が全て同じ型であることをM008で検査する。

### 3. MIR型検証(`LUMA-M014` を追加。M013を拡張)
- **M013**(Ref型と即値型の取り違え。ADR 0030を拡張): `NewArray` の結果型が配列型でない、`ArrayGet`/`ArrayPush`/`ArraySet` の対象が配列型でない(`Int` や `Ref[String]`)。`Const`・`Unary`/`Binary`・`Concat`・`StrMeasure` へのRef型の混入は、これまでの規則が配列型にも効く(`heap_ref?` が配列型を含むため)。
- **M014**(配列の要素型の不一致): `NewArray` の要素の型・`ArrayPush`/`ArraySet` の値の型が配列の要素型と違う、`ArrayGet` の結果型が要素型と違う。
- 添字が `Int` でない、`push`/`set` の結果がUnitでない、`branch` の条件が配列、`return`/代入先/引数/phiの型の不一致は従来どおり **M008**。
- 案(不採用): 全てM008に統合する。「型は同じ種類だが配列の中身の型が違う」を区別でき、検証器の失敗から原因を読み取りやすいので別codeにした。診断codeの追加はこれ1つ。

### 4. GCルート
ADR 0030 第5節と同じ。配列固有の点だけ書く。
- **MIRインタプリタ**: 配列の要素(ObjRef)は配列オブジェクトの `fields` に入り、自作Heapの走査(ADR 0014)が辿る。インタプリタは全フレームの値環境とローカルをルートとして返す(変更なし)。`NewArray` は要素を値環境に置いたまま割り当てる(割当ての前に回収するので、要素も、できあがる配列も回収されない)。戻り値は、呼び先のフレームを捨てて呼び出し元の値環境へ入れる間に割当てが無いので漏れない。返された配列の要素(文字列など)は、配列の `fields` からだけ辿れても生きている。
- **バイトコード経路**: 値ごとの隠しslot(フレームのローカル=VMのルート)に配列の参照が入る。`NEW_ARRAY` は要素を値スタックに積んだ状態で割り当てる。VM・Verifierは変えない。
- 精密なルート(生存解析)は将来。値環境全体を保つ保守的な方式のまま。
- 検査: gc-stressで全配列プログラムの値・trapが変わらないこと、割当ての途中(内側の配列を作った後、外側を作る前)で一時値が生きていること(回収後の生存数 `[0, 1, 2]`)、ルート登録を外すと回帰テストが失敗すること(手で確認した)。

### 5. バイトコード生成の配列型表
`Bytecode::Program#array_types` は、`NEW_ARRAY` の型の添字が引く表(ADR 0017)。`BytecodeGen` は、使った配列型を現れた順に並べて表を作る。関数の仮引数・戻り型の配列型は、型の記号をそのまま使う(Verifierが要素型を既知として検査する)。`.lbc` の形式は変えない。

## 受け入れ条件との対応
| 受け入れ条件 | 満たし方 |
|---|---|
| HIR・MIRのlowering、範囲外はmay_trap、trapの表し方をADRに追記 | `HIR::ArrayLit/Index/ArrayPush/ArraySet`、`MIR::NewArray/ArrayGet/ArrayPush/ArraySet`。trapの表し方は ADR 0034 |
| MIR検証器の型検査(M013・M014)、SSA(phi・支配) | `Verifier::TypeChecks#check_array_types`。phiはM008 |
| 最適化器の分類表(未使用でもtrap・副作用のある命令を消さない/動かさない) | `Optimizer::Effects`(ADR 0034) |
| `luma hir`/`luma ir`/`luma run --via ...` と差分テスト | `test/unit/mir_array_differential_m8_test.rb`、`test/integration/ir_array_cli_m8_test.rb` |
| gc-stress、ルート漏れ回帰 | `test/unit/mir_array_gc_m8_test.rb` |
| 範囲外の構文は `LUMA-H001` | `each` ブロック・`Array[Bytes]`・構造体の配列など(`test/unit/hir_array_m8_test.rb`) |
| 教材 | `docs/lessons/m8-heap-arrays.md` |

## 未実装・制約
- 配列の長さ・`pop`・スライス・`each`・添字代入・配列の比較/補間は言語に無い(ADR 0017)ので、MIRにも無い。
- 要素が `Bytes`・構造体・列挙型の配列は未対応(H001)。
- ルートは保守的(値環境全体)。`luma run` の既定は従来のAST→バイトコード経路のまま(ADR 0027)。
- 性能(固定ワークロード比)は未測定。

## 影響
- 追加: `lib/luma/hir/lowering_arrays.rb`、`examples/mir_array.lm`、`docs/lessons/m8-heap-arrays.md`、テスト。
- 変更: `HIR::TypeTable`(動的な配列型、`element_of`)、HIRの節点・表示、MIRの命令・lowering(`lowering_heap.rb`)・検証器(M014)・インタプリタ(`interpreter_heap.rb`)・`BytecodeGen`・`Printer`・`Operands`(値の置換に、配列命令のオペランドを足した)・`Optimizer::Effects`。既存テスト1件の期待(配列がH001だった例)を、仕様の変更(配列を対応)に合わせて、`each` ブロックのH001に差し替えた。
- バイトコードVM・Verifier・`.lbc`・既存の診断code(M014以外)は変えない。`lib/luma/mir/egraph/` と最適化器の接続口は変えない。
