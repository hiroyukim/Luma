# ADR 0048: `defer` のMIR化 — 解放リスト方式(Issue #39)

日付: 2026-12-25 / 状態: 承認済み(2026-12-25、luma-cycleが自動承認。ユーザー委任。性能: 固定ワークロード比1.00、examples比1.03)。根拠は設計書(compiler_blueprint)3.4・7節(明示的close/defer)・12節 M6「終了全経路で資源解放」・M8、ADR 0020(deferの意味)、0027(HIR/MIR)、0030(Hostを使う組込みはH001)、0041(`try` のMIR化)。設計書とADRが定めない細部は、最小で保守的に置いた暫定判断で、見直してよい。

## 範囲
HIR→MIR→(バイトコード→VM | MIRインタプリタ)の経路で `defer do ... end` を扱う。これまで `LUMA-H001` だった。
- 範囲外(`LUMA-H001` のまま): `do` ブロック(一般の閉包)・interface/impl・Hostを使う他の組込み(`host_write_line` など)・`Std::IO/FS`。
- 変えないもの: 参照評価器・AST経路のコード生成・バイトコードVM・Verifier・`.lbc`(既存の `DEFER`・`DEFER_END`・`RES_OPEN`・`RES_CLOSE` を使う。命令は足さない)・型検査・`lib/luma/mir/egraph/`。
- Host組込みの範囲とMIRの検証・分類は ADR 0049。

## 案と選択(目立たせる): LIFO実行の表現
| 案 | 内容 | 採否 |
|---|---|---|
| A. ブロック複製 | 関数の出口(return・Err伝播・通常終了・trap)ごとに、登録済みdeferの本体を逆順に複製する | 不採用 |
| B. 解放リスト | 登録は命令(`DeferPush`)にし、実行時に関数のフレームごとの登録の列へ積む。関数の終了が、その列を逆順に実行する | **採用** |

理由: ADR 0020の意味は「登録は実行時」(`if`・`while` の中の `defer` は、実行された回数だけ登録される。実行されなかったものは登録されない)で、本体は「登録時点のローカルの写し」を見る。Aは、出口ごとに「どのdeferが登録済みか」を静的に決める必要があるが、ループ内の登録は回数が実行時にしか決まらず、静的に決められない(出口の組合せがループの反復数で変わる)。trapは命令の途中で起きるので、出口のブロックを経由しない経路もある(再帰上限の R002、呼び先のtrapを含む)。Bなら、return・Err伝播(`try` の早期return)・trapを、同じ「フレームを外す前に解放リストを実行する」1か所に集められる。VMがすでにこの意味で動くので、MIR経路もVMと同じ構造になり、差分テストで一致を見やすい。

## 暫定判断
1. **HIR: `Defer(body, captures, locals, type, span)`。** `body` は本体の式(Unit)。`captures` は「登録より前に宣言済みで、本体が代入より先に読む(`LocalGet`)ローカル」(宣言順。`HIR::ExposedReads` が評価順にたどる)。`locals` は本体の中だけで使うローカル(本体の中で作った名前・case の束縛)。型検査が、本体で読めるのは登録前に代入済みの名前だけと保証している(T002・T003)ので、`captures` は登録時に必ず値を持つ。`HIR::Walk`(`lib/luma/hir/walk.rb`)が木を走査する。
2. **MIR: 本体は別関数(`defer_body: true`)、登録は `DeferPush(dest, type, callee, name, arguments)`。** 本体の関数の仮引数は `captures` と同じ順・同じ型で、**登録時に読んだ値の写し**を受ける(`LoadLocal` を `DeferPush` の直前に置く)。登録より後のローカルの更新は、本体から見えない。本体の中の代入は、本体のローカル(仮引数の写し)にだけ効き、関数のローカルへ戻らない。配列・構造体・文字列(参照型)は参照を共有する(ADR 0020 2)。本体の名前は `<関数名>$defer<N>`(`luma ir` に `[defer-body]` と出る)。`destはUnit`。
3. **LIFOはMIRの命令列に現れない。** `Return` 終端と、trapする命令・終端は、MIRの意味として「フレームを外す前に、解放リストを登録の逆順に実行する」。したがって、`Return` の前に本体を並べたり、`return` ごとに複製したりしない(複数の `return` があっても本体の関数は1つ)。検証器・SSA・最適化器は、`Return` を普通の終端として扱う。
4. **MIRインタプリタ**(`MIR::Interpreter`): フレームに登録の列(`Deferred(callee, arguments)`)を持つ。関数の終了(値・return・trap)で、後の登録から本体を実行する。本体は新しいフレーム(値環境・ローカル)で動くが、**呼出しの深さは増やさない**(VMは本体を呼出し元のフレームの中で実行する。深さの上限 R002 の発生位置をそろえる)。本体の失敗は元の失敗に付加(ADR 0020 3: 元がtrapなら元が主、元が値の返却なら最初に失敗した本体のtrapが主。残りのdeferは実行を続ける)。巻き戻しは、呼び先の関数がフレームを外す前に自分のdeferを実行する(内側から外側)。再帰の上限 R002 も同じ。
5. **バイトコード**(`MIR::BytecodeGen`): VMの `DEFER e` ... `DEFER_END` の領域へ、本体の関数を展開する(`DeferPush` ごとに1回)。`DEFER` はフレームのローカル全体の写しを取る(ADR 0020)ので、本体の仮引数は「登録時の値を持つ親の値のslot」を指すようにし、本体のその他のローカル・値は親のslotの続きに割り当てる。本体の `Return` は `DEFER_END` へのjumpにする(Verifierは本体内の `RETURN` を禁止する)。本体の関数は、バイトコードの関数としては出さない(`Call` できない)。値(destのUnit)は `CONST ()` で作る。VM・Verifier・`.lbc` は変えない。
6. **GCルート**(CLAUDE.md 第7節): 待機中のdeferの登録時の値の写しは、(a) MIRインタプリタではフレームの `defers` をルートに加え、(b) VMでは既存のフレームの登録済みdefer(ローカルの写し)がルートである。登録の後で変数を別の値に変えても、写しだけが指す文字列は、本体が実行されるまで回収されない(`mir_defer_gc_m8_test.rb`)。戻り値は、本体の実行中も値環境(スタック)にルートとして残る。
7. **最適化**: ADR 0049(`DeferPush` は writes_state/io。消さず、動かさず、`Param`・定数の畳み込みで値が変わっても、本体へ渡す値は保たれる)。本体の関数は、どこからも `Call` されないが、`DeferPush` が参照するので、消さない(関数単位の削除をする最適化は無い)。

## 受け入れ条件との対応
| 受け入れ条件 | 満たし方 |
|---|---|
| LIFO。方式はADRに案と理由 | 本ADR「案と選択」。`mir_defer_differential_m8_test.rb`(逆順・ループ内の登録) |
| return・分岐・ループ脱出・trap・Err伝播の全経路の差分テスト | `mir_defer_differential_m8_test.rb`(8経路: 評価器・AST経路VM・MIR VM・MIRインタプリタ・SSA・最適化) |
| Host資源は最小限 | ADR 0049。`open_resource`・`close_resource` だけ |
| MIR検証器・SSA・最適化器で消さない・動かさない | ADR 0049。`mir_defer_verifier_optimizer_m8_test.rb` |
| gc-stress・差分テスト(固定seed) | `mir_defer_gc_m8_test.rb`、乱数プログラムの差分(seed固定) |
| 範囲外はH001 | `do` ブロック・他のHost組込み。`mir_defer_lowering_m8_test.rb` |

## 未実装・制約(推測で確定しない)
- 登録時の写しは「ローカル全体」ではなく「本体が代入より先に読むローカル」(`HIR::ExposedReads`)だけで、観察できる意味(ADR 0020 2)は変わらない。型検査(T002・T003)が、本体が先に読む名前は登録時に代入済みと保証していることに依存する。同名の外側のローカルが登録時に未代入でも、本体が先に代入するなら写さない(回帰テストあり)。ExposedReadsの精度が型検査の「代入済み」判定より低いと、写す名前が増え、未代入の読出し(V009)で拒否されうる(黙って誤った値にはならない)。
- 本体の関数ごとに登録時の値を引数で渡すので、ループ内の登録は反復ごとに写しを作る(最適化は未着手)。
- タスクキャンセル時のdefer(M10)。
- 性能は未測定(既定の `luma run` は従来のAST経路のまま。ADR 0027)。

## 影響
- 追加: `HIR::Defer`・`HIR::Walk`・`lib/luma/hir/lowering_defers.rb`、`MIR::DeferPush`・`lib/luma/mir/{defer_instructions,lowering_defers,bytecode_defers,verifier_defers}.rb`、`examples/mir_defer.lm`、`docs/lessons/m8-defer.md`、テスト。
- 変更: `MIR::Function` に `defer_body`(既定 false)、インタプリタ(フレームの登録の列・`resources:`)、`BytecodeGen`(領域の展開)。既存のH001拒否テスト(`defer`・`open_resource`)は、受け入れ条件の変更として、MIR化後の検査へ置き換えた。
