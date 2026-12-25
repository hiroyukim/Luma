# ADR 0039: 列挙型・case/in・Option/ResultのMIR化 — 型表・命令・検証・GCルート(Issue #34)

日付: 2026-12-25 / 状態: 承認済み(2026-12-25、luma-cycleが自動承認。ユーザー委任)。根拠は設計書4節(IR境界)、6節(MIR、`may_trap`/`reads_state`/`writes_state`/`io`)、7節(ObjRefと即値の区別、ルート、gc-stress)、12節 M8、ADR 0018(列挙型・case/in)・0019(Option/Result)・0027・0028・0030・0033・0035(本ADRはその型表・命令・検証・GCルートの方針に従う)。

## 範囲
これまで `LUMA-H001` で拒否していた列挙型を、HIR→MIR→(バイトコード→VM | MIRインタプリタ)の経路で扱う。
- 対象: 利用者の列挙型の宣言 `enum Name ... end`(引数なし・複数引数のコンストラクタ、自己再帰 `List = Nil | Cons(Int, List)` を含む)、コンストラクタ式 `Circle(3)` / `Empty`、`case/in/else/end`(束縛・`_`・`else`・式としての値・文としての `case`・腕の中の `return`)、`Option[T]`/`Result[T,E]`(標準preludeの単相化済みの型。`Some`/`None`/`Ok`/`Err` の生成と照合)。列挙型のローカル・仮引数・戻り値・`if` の合流・`while` 内の再代入。payloadの型は `Int`/`Bool`/`Unit`/`String`/配列/構造体/別の列挙型。**列挙型を要素にする配列**(`Array[Shape]`)と、**列挙型をフィールドに持つ構造体**も、型表の合成で自然に通る(第1節)。
- 範囲外(`LUMA-H001` のまま): **`try(expr)` と `defer`**、payloadが `Bytes` の列挙型、利用者が宣言したジェネリックな列挙型(`enum Box[T]`。単相化済みの `Option`/`Result` は使える)、`impl`/`interface`/メソッド、ブロック付きメソッド、ジェネリクス・`module`/`require`。バイトコードVM・Verifier・`.lbc`・`TRAP` 命令は変えない。
- **ペイロードの書込み**: 言語に無い(列挙型は不変)ので命令を作らない。コピー境界は構造体と同じ(ADR 0035: 代入・引数渡しで値をコピーしない。不変なので共有しても観察できない)。

## 暫定判断(目立たせる)
### 1. 型表に列挙型を足す(ADR 0030・0033・0035の動的な型表の続き)
`HIR::TypeTable` は、型検査の結果(`TypedNode#enums`。単相化済みの `[[型名, [[コンストラクタ名, [payloadの型]], ...]], ...]`)を第2引数で受け取り、`id_of(型の記号)` で最初に引かれたときに `t5...` を割り当てる(payloadの型が先)。`Option[Int]`・`Result[Int,String]` も同じ表に載る(使われた位置の型注釈・式で載る)。HIRのlowering(`intern_enums`)は、宣言された列挙型を宣言順に(構造体の後に)載せる。
- `heap_ref?` は列挙型でも真。観察出力は `Ref[Shape]`・`Ref[Option[Int]]`。`enum?(id)`・`variants_of(id)`(宣言順の `[コンストラクタ名, [payloadの型のID]]`)・`variant_index(id, 名前)`・`enum_ids` を足した。
- **自己参照の許可と拒否**: 列挙型を挟む自己参照(`List`、構造体と列挙型が互いを含む `Node{next: Link}` / `Link = Nil | To(Node)`)は値を作れるので許す。IDは、参照される時点で先に予約する(完成の前に引かれたとき)。列挙型を挟まずに自分自身へ戻る構造体(`struct N{next: N}`、`Array[N]` を含む)は値を作れないので従来どおり拒否する。
- **載せ始める前に拒否を決める**(`HIR::RejectedDeclarations`): 載せ始めてから失敗すると表に半端な型が残るので、(1)列挙型を挟まない構造体の自己参照、(2)範囲外の型(`Bytes` など)を含む宣言、(3)それらを含む宣言を、宣言の依存グラフの不動点で先に求める。拒否された宣言は `id_of` が `nil` を返し、HIRが `LUMA-H001`(Spanは範囲外のpayloadの型)にする。
- **既存の範囲外の記述を、本ADRで「対象」に改める**: ADR 0035 は「フィールドが列挙型(`Option` を含む)の構造体は H001」としていたが、列挙型が型表に載った結果、フィールドの型が表にある条件を満たす。バイトコードの構造体表・Verifierは列挙型のフィールドを既に許す。これに合わせて既存テスト1件(`Option[Int]` のフィールドがH001)を、`Option[Bytes]` のフィールドがH001、という同じ意図の例に差し替えた(ADR 0035 第1節の配列の例と同じ扱い)。
- (ADR 0044 で改めた: 現在は単相化した `Box[Int]` が型表に載る。以下は当時の判断。)利用者が宣言したジェネリックな列挙型 `enum Box[T]` は、単相化されれば型表に載せられるが、Issueの範囲外(「ジェネリクス」)なので、宣言の位置で `LUMA-H001` にした(案: 通す。不採用 — 範囲を広げず、ジェネリクスの単位で扱う)。
- 案(不採用): 列挙型専用の型構築子を持つ。型の記号(`:Shape`・`:"Option[Int]"`)1つで足り、型検査・コード生成・Verifierが共有する記号とそのまま対応するので、不採用。

### 2. HIRとMIRの命令
| HIR | MIR | 意味 | バイトコード |
|---|---|---|---|
| `VariantNew(constructor, variant, fields)` | `NewVariant(variant, constructor, fields)` | payloadを左から右に評価してから、実行のたびに新しい `Ref[E]` を割り当てる | payloadを `LOAD_LOCAL` → `NEW_VARIANT [列挙型表の添字, コンストラクタの位置]` |
| `Case(subject, arms)` / `CaseArm` | `IsVariant(value, variant, constructor)` + `branch` | 対象を1回評価。腕を上から `IsVariant` の真偽で分岐 | `IS_VARIANT [e, v]` → `JUMP_IF_FALSE` |
| 腕の束縛(腕ごとの新しいローカル) | `VariantField(value, variant, constructor, index)` + `StoreLocal` | 選ばれた腕の入口で、`_` 以外のpayloadを読む | `GET_VARIANT_FIELD [e, v, j]` |
- 評価順は評価器・VMと同じ(ADR 0018): 対象は**1回だけ**評価して値(ObjRef)にし、すべての腕の判定とpayloadの読みがその同じ値を読む。腕は上から。選ばれた腕の本体だけを評価する。payloadの式は左から右に、すべて評価し終えてから割り当てる。
- **最後の腕は判定しない**(`else` でなくても。型検査が網羅を保証済み。VMの `case` と同じ)。これにより「どの腕にも当たらない」経路を作らず、Trap終端も増えない。
- 束縛は腕ごとの新しいローカル(HIRで新しいSymbolId)。外側の同名ローカルは隠すだけで書き換えず、腕の後に元へ戻る。腕の中の代入は束縛を更新するだけで外側に影響しない(ADR 0018)。腕の中で初めて代入された名前は、`case` の後も残る(評価器と同じ)。
- 値を持つ `case`(`Int`/`Bool`/ヒープ参照)は、`if` と同じく隠しローカルへ代入して合流する(phiはSSA構築で作る)。`Unit`/`Never` は合流で `Unit` を作る。全ての腕が `return` で終わると合流ブロックは到達不能で、作らない。
- 分岐はCFGの `Branch` に展開する(Issueの「Branch/Switch相当」。`Switch` 終端は作らない。VMの `IS_VARIANT` + `JUMP_IF_FALSE` と1対1で、検証器・SSA構築・臨界辺の分割・最適化を変えずに済む)。
- 案(不採用): `Switch` 終端を足す。検証器・SSA・バイトコード生成・全passの変更が要り、このIssueの触る範囲を超えるので、不採用。

### 3. MIR型検証(`LUMA-M016` を追加。M013を拡張)
- **M013**(Ref型と即値型の取り違え): `NewVariant` の結果型が列挙型でない、`IsVariant`/`VariantField` の対象が列挙型でない(`Int`・`Ref[String]`・配列・構造体)。`Const`・`Unary`/`Binary`・`Concat`・`StrMeasure`・配列命令へのRef型の混入は、これまでの規則が列挙型にも効く(`heap_ref?` が列挙型を含む)。
- **M016**(列挙型のコンストラクタ・payloadの不一致): 命令の `variant` が範囲外、`constructor` が宣言の名前と違う、`NewVariant` のpayloadの個数・型が宣言と違う、`VariantField` の `index` が範囲外、結果の型がpayloadの型と違う。
- `IsVariant` の結果がBoolでない、`branch` の条件が列挙型、`return`/代入先/引数/phiの型の不一致は従来どおり **M008**。
- 診断codeの追加はM016だけ(M015まで使用済み)。別Issue(#30)が同時にM016を使う場合は、どちらかを振り直す(未確認)。

### 4. 実行時のtrap
`VariantField` は、値が指定のコンストラクタでなければこの命令がtrapする(**LUMA-R004**、Spanは命令のspan。VMの `GET_VARIANT_FIELD` と同じcode・メッセージ)。コンパイラは `IsVariant` の判定で真になった腕のブロックにだけ置くので、検証済みのコンパイラ出力では起きない。手書きのMIR(検証器は変種までは証明できない)でも、MIRインタプリタ・VMが同じtrapにする(テストで確認)。CFGの辺にはしない(配列の範囲外・ADR 0033と同じ)。`IsVariant` と `NewVariant` はtrapしない。

### 5. GCルート
ADR 0030 第5節・ADR 0033 第4節・ADR 0035 第4節と同じ。列挙型固有の点だけ書く。
- **MIRインタプリタ**: payload(ObjRefまたは即値)は列挙値オブジェクトの `fields` に入り、自作Heapの走査(ADR 0014)が辿る。インタプリタは全フレームの値環境とローカルをルートとして返す(変更なし)。`NewVariant` はpayloadの値を値環境に置いたまま割り当てる。**`case` の対象の値(ObjRef)は値環境にあるので、腕の中で何度割り当てても回収されない**。腕で束縛したpayload(文字列・配列・別の列挙値)は、ローカルと値環境が持つ。戻り値は呼び先のフレームを捨てて呼び出し元の値環境へ入れる間に割当てが無いので漏れない。
- **バイトコード経路**: 値ごとの隠しslotに列挙値の参照が入る(フレームのローカル=VMのルート)。`NEW_VARIANT` はpayloadを値スタックに積んだ状態で割り当てる。VM・Verifierは変えない。
- 精密なルート(生存解析)は将来。値環境全体を保つ保守的な方式のまま。
- 検査: gc-stressで全列挙型プログラムの値・trapが変わらないこと、割当ての途中で一時値が生きていること(`Pair(Leaf("a"), Leaf("b"))` の回収後の生存数 `[0, 1, 2, 3, 4]`)、呼び先から返った列挙値とそのpayload(配列・文字列)、腕で束縛したpayloadを使った後続の割当て、payloadの配列に後から入れた文字列、共有した内側の列挙値がルートから辿れること。

### 6. バイトコードの列挙型表
`BytecodeGen` は型表の列挙型から、表の順に `Bytecode::EnumType`(`name` は型の記号の文字列 `Option[Int]`、`variants` は宣言順の `[コンストラクタ名, payloadの型の記号の列]`)を作る。`.lbc` の形式は変えない。

## 受け入れ条件との対応
| 受け入れ条件 | 満たし方 |
|---|---|
| HIR・MIRのlowering(生成・variant判定・フィールド取出し・case/in・Option/Result) | `HIR::VariantNew/Case/CaseArm`(`Lowering::Enums`)、`MIR::NewVariant/IsVariant/VariantField`(`Lowering::Variants`)。`try`・`defer` はH001のまま |
| MIR検証器の型検査(M013・M016)、SSA(phi・支配) | `Verifier::EnumChecks`。phiはM008 |
| 最適化器の分類表(未使用でもtrap・副作用のある命令を消さない/動かさない) | `Optimizer::Effects`(ADR 0040) |
| `luma hir`/`luma ir`/`luma run --via ...` と差分テスト | `test/unit/mir_enum_differential_m8_test.rb`、`test/integration/ir_enum_cli_m8_test.rb` |
| gc-stress、ルート漏れ回帰 | `test/unit/mir_enum_gc_m8_test.rb`、`mir_enum_gc_roots_m8_test.rb` |
| 範囲外は `LUMA-H001` | `test/unit/hir_enum_reject_m8_test.rb` |
| 教材 | `docs/lessons/m8-heap-enums.md` |

## 未実装・制約
- `try(expr)`・`defer`(別Issue)、利用者のジェネリックな列挙型・`impl`。
- 列挙型の比較・表示・補間は言語に無い(ADR 0018)のでMIRにも無い。
- `main` が列挙型を返すプログラムの実行結果(`EnumValue`)は、式プログラム(`case Some(3) ...`)でだけ確かめた(`def main: Int` の制約)。
- ルートは保守的(値環境全体)。`luma run` の既定は従来のAST→バイトコード経路のまま(ADR 0027)。
- 性能(固定ワークロード比)は未測定。

## 影響
- 追加: `lib/luma/hir/lowering_enums.rb`、`lib/luma/hir/printer_enums.rb`、`lib/luma/hir/rejected_declarations.rb`、`lib/luma/mir/lowering_enums.rb`、`lib/luma/mir/verifier_enums.rb`、`examples/mir_enum.lm`、`docs/lessons/m8-heap-enums.md`、テスト。
- 変更: `HIR::TypeTable`(列挙型・自己参照・拒否の事前決定)、HIRの節点・表示(`enums:` 行)、`HIR::Lowering`(`lower_other_statement`・`lower_var`)、MIRの命令・lowering・検証器(M016)・インタプリタ(`interpreter_heap.rb`)・`BytecodeGen`(列挙型表)・`Printer`・`Operands`・`Optimizer::Effects`。
- バイトコードVM・Verifier・`.lbc`・既存の診断code(M016以外)は変えない。`lib/luma/mir/egraph/` と最適化器の接続口は変えない。
