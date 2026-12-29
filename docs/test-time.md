# テスト・差分テストの所要時間(Issue #84、ADR 0090)

根拠: Issue #84、[ADR 0090](adr/0090-test-time-reduction.md)(承認済み)、ADR 0076・0083・0084・0086、CLAUDE.md 4節。目的: 検査の強さを落とさずに、全テストの所要時間を縮める。

## 計測の条件(再現手順)
- 日付: 2026-12-27。基準のコミット: `518a6a1`(main)。機体: 12コア、Ruby 3.2.3。**他のエージェントが同じ機体でテストを走らせていたため、実時間は負荷で変わる**(計測の開始時の load average は、基準 約12・途中の中間計測 約15〜40・最終 約3〜17)。そのため実時間と別に、**CPU時間(user+sys)**も記録する(負荷に左右されにくい)。
- コマンド: `time bundle exec ruby -Ilib:test test/run.rb -v`(`BUNDLE_PATH` は開発gemの置き場所)。

## 現状の内訳(変更前。`518a6a1`)
| 項目 | 値 |
|---|---|
| 実時間 | 1809秒(30分09秒) |
| CPU時間(user+sys) | 5813 + 552 = 6365秒(平均 約3.5コア。差分テストの子プロセスは6並列、他のテストは直列) |
| 実行数・アサーション数 | 3509 runs、63868 assertions、失敗0・エラー0・skip 0 |

クラス別の実時間(1件ずつの合計。直列で走る。負荷あり): SH2ParserCorpusTest 331秒、SH2LexerMutationTest 322秒、SH2ParserMutationTest 276秒、LbcCLITest 116秒、SH2LexerCorpusTest 110秒、SH2ParserExpectationsTest 93秒、SH2CompletionTest 55秒、EGraphCompareDifferentialM9Test 36秒、DiffShortCLITest 31秒。差分テスト系(Lexer・Parser のコーパスと変異、完了判定、短縮)が約1100秒で、残りの約700秒は他のCLI・VMテスト(直列)。

作業量の見積もり(C1 の起動は、Ruby 製VM上で1回 約0.25秒、負荷時は約0.8秒): Parser コーパス 281入力×4形態、Lexer コーパス 97入力×4形態、変異(Lexer 12件×21入力×4形態、Parser 17件×26入力×2形態、Parser後半 18件×16入力×2形態)。変異ごとに全入力で C1 を走らせていた。

## 採用した案と、前後の所要時間
計測は、案を足した順に全テストを1回ずつ(負荷が違うので、実時間は目安。CPU時間と実行数を併記)。

| 段階 | 変更 | 実時間 | CPU時間 | runs / assertions |
|---|---|---|---|---|
| 基準 | (なし) | 1809秒 | 6365秒 | 3509 / 63868 |
| 1 | 案1(並列度 = コア数、スロット)、案2(重複の除去)、案4(不一致で打ち切り)、同じソースの C1 は1回だけビルド、C0 の結果の共有、差分テストのクラスを `parallelize_me!` | 1475秒 | 6092秒 | 3524 / 64252 |
| 2 | 案4(変異の手がかりの入力)、テストファイルを別プロセスへ分割(`test/run.rb`) | 791秒 | 4891秒 | 3555 ※ |
| 3 | 分割の修正(require で結ばれたファイルは同じ子へ、隠れていた require 漏れの補修) | 695秒 | 4660秒 | 3542 / 64374 |
| 4 | 子をまたぐスロット(`FileSlots`)で、子プロセスの同時数を機体全体で JOBS に | 453秒(7分33秒) | 5033秒 | 3544 / 64378 |
| 最終 | 名前の絞り込み(`-n`)で該当が無い子を失敗にしない修正を足した最終の木 | **478秒(7分58秒)** | 5147秒 | 3545 / 64383 |

※ 段階2は、require で結ばれた2組(`mir_enum_gc_roots_m8_test`→`mir_enum_gc_m8_test`、`sh2_read_failure_cli_test`→`sh2_main_cli_test`)を別の子へ分けたため15件が二重に走り(3555件)、隔離で隠れた require 漏れ(`MIRLoweringM8Test` の `M4Programs` 等)で1件のエラーが出た。段階3で直した。

- **最終**: 実時間 1809秒 → 478秒(**約74%減、3.8倍**。段階4の453秒も同程度)。目標(半分以下)を、負荷の差(基準は load 約12、最終は約4〜8)を含めても満たす。CPU時間は 6365秒 → 5147秒(約19%減。残りは並列化による短縮で、作業量の削減は変異テストと重複の除去)。
- **同じテスト数・アサーション数**: 基準 3509 runs・63868 assertions に、追加した新規テスト(`diff_parallel_test` 22件、`shard_runner_test` 14件。アサーション計 515)を足した数に一致する(最終 3545 runs・64383 assertions = 3509+22+14、63868+452+63)。既存のテストの削除・skip は0。
- 残る長い子(最終の分割での実時間): `sh2_parser_corpus_test` 452秒、`sh2_parser_expectations_test` 429秒、`sh2_lexer_corpus_test` 344秒、`sh2_lexer_cli_test` 261秒、`sh2_parser_mutation_test` 259秒。子をまたぐスロットで機体を使い切っている(CPU使用 約1100%)ので、これ以上は作業量(C1 の起動回数)を減らす案(下の「残りの案」)が要る。
- CI(GitHub Actions `ubuntu-24.04`)のコア数: 未確認(公式の仕様では公開リポジトリは4コアとされるが、このリポジトリの実行は未計測)。`test/run.rb` は実行時のコア数で分けるので、CI の構成(`ci.yml`)は変えない。CI の所要時間は、変更後の最初の実行で確かめる(未計測)。

## 検査の強さが落ちていないことの根拠
| 案 | 何を変えたか | 強さが同じである理由 |
|---|---|---|
| 並列度・スロット・別プロセスへの分割 | 同時に走らせる数、テストファイルの割り当て | 実行するテストの集合は同じ(分割は全ファイルをちょうど1回ずつ。`shard_runner_test`)。結果の順序・集計は入力の順序で決定的(`diff_parallel_test`: 並列度 1・2・5・16 で結果と報告が同じ)。子が非0・集計行なし・失敗・エラー・読込失敗・0件は全体の失敗(実測: 失敗するテストと構文エラーのファイルで終了コード1、0件でも1) |
| 案2 Parser コーパスの tokens 系の重複 | Lexer コーパスと同じ入力(examples 28・生成 10・診断 5)の `tokens`・`tokens --json` を、Parser コーパスで比べない | Lexer コーパスが同じ名前・同じ内容の入力を4形態で比べる(`test_parser_corpus_drops_only_token_modes_already_covered_by_lexer_corpus` が、共有と判定した入力の内容が一致することを検査)。Parser にしか無い境界入力(233件)は4形態のまま |
| 案4 変異の打ち切りと手がかり | 変異ごとに、手がかりの入力(全入力で不一致が出た入力の先頭2件)だけを先に比べ、検出できれば終える。不一致が出たら残りを始めない | 検出の定義(基準が全件一致で、不一致が増えた)は同じ。手がかりで検出できなければ全入力へ広げる(`Mutation.detect`、`test_detect_falls_back_to_the_full_corpus_when_hints_are_stale_or_missing`)ので、手がかりが古くても検出できる変異は減らない。CATALOG 全47件(Lexer 12・Parser 前半17・後半18)は、変異ごとのテストが引き続き検出を検査する(全件合格)。実測: Lexer の12件は全て手がかりの段階で検出(15秒。従来は全入力で約25秒/件)。基準(変異前)の比較は全入力・全形態のまま |
| 同じものを2回作らない | 同じソースの C1 は1回だけビルド、同じ入力の C0 結果を共有 | `.lbc` は決定的(ADR 0068)、C0 は同じ入力で同じ結果。C1 の実行結果は共有しない(検査の対象のため毎回走らせる) |

## 残りの案(この Issue では実施しない)
- **案3**: C1 の `ast` を複数ファイル1プロセスで処理する入口。C1 の起動(約0.25秒、Ruby 製VM上)が支配的なので、効果は大きい。`compiler/main.lm`・`cli.lm` の変更を伴い、#75・#83 と衝突するため見送った。ADR を足して別 Issue にする。
- **案5(夜間)**: CI を夜間の全件(`rake diff:full` 相当)と、通常の短縮版に分ける案。必須の検査(Lexer・Parser の C0 一致、変異全件の検出)を通常の CI から外すことになるので、採らなかった。ユーザーの確認が要る。CI のジョブ分割(複数ジョブで並列)は、`test/run.rb` が1ジョブの中でコア数ぶんに分けるので、不要と判断した。
- **未調査**: 子ごとの時間が長い `sh2_parser_expectations_test`(429秒)・`sh2_lexer_cli_test`(261秒)の内訳は未調査。
- **lib の補修(別 Issue 案)**: `lib/luma/compiler.rb` が `TypedNode` を autoload せずに参照する(`Luma::Compiler::TypedNode` の `NameError`)。型検査器より先に Compiler だけを使うと落ちる。全テストを1プロセスで走らせていた間は、他のファイルが先に型検査器を読んで隠れていた。テストでは `test/test_helper.rb` が先に読んで回避した(lib は触っていない)。隔離実行(1ファイルずつ)の出力は、作業中に `execution_test`・`verifier_test` 等で再現した。

## 運用
- 差分テストの子プロセス数: `LUMA_DIFF_JOBS=N`。テストファイルの分割数: `LUMA_TEST_JOBS=N`(1なら従来どおり1プロセス)。不正な値は拒否する。
- 変異の手がかりの作り直し(新しい変異を足したとき、または `compiler/` を変えたとき): `ruby --disable-gems -Ilib -Itest test/diff_main.rb mutate-hints` の出力を `test/diff_mutation_hints.rb` の `TABLE` へ貼る。作り直さなくても検出の強さは変わらない(全入力へ広げるので遅くなるだけ)。
- `rake diff:mutate` は手がかりを使わず、全入力(不一致で打ち切り)で比べる。

## Issue #87: テスト時間の追加の短縮(ADR 0105)
根拠: Issue #87、[ADR 0105](adr/0105-resident-c1-for-differential-tests.md)(承認済み)、ADR 0090・0076。SH3 の #78〜#86 で差分・変異テストが増え、全テストが約30分に戻っていたので、さらに縮めた。

### 計測の条件
- 日付: 2026-12-28。基準: `main` の `7c7dd27`。機体: AMD Ryzen 5 5500U(6コア・12スレッド。SMT)、Ruby 3.2.3。**計測の前に `ps` で、無関係の重いプロセスが無いことを確認した**(負荷は、計測の前で load average 約1〜4。計測の中の負荷は、そのテスト自身のもの)。CPU時間は user+sys。「単独」は、テストファイルを1つだけ `LUMA_TEST_JOBS=1 LUMA_TEST_FILES=<ファイル> ruby -Ilib:test test/run.rb` で走らせた値(差分テストの子プロセスは12並列)。
- 全テストの前後(同じ機体・同じコマンド `time bundle exec ruby -Ilib:test test/run.rb -v`):

| | 実時間 | CPU時間(user+sys) | runs / assertions |
|---|---|---|---|
| 前(`7c7dd27`) | **1743秒(29分03秒)** | 18404 + 2080 = 20484秒 | 4321 / 72617、失敗0・エラー0・skip 0 |
| 後(ADR 0105) | **836秒(13分56秒)** | 8520 + 694 = 9214秒 | 4329 / 72685、失敗0・エラー0・skip 0 |

実時間は **52%減(2.1倍速)**、CPU時間は **55%減**。runs は新規テスト8件(`test/unit/c1_pool_test.rb`)の分だけ増え、既存のテストの削除・skip は0。CI(`ubuntu-24.04`)の所要時間は未計測(変更後の最初の実行で確かめる)。CI が約37分だったのは、同じ作業量(CPU時間)を少ないコアで走らせていたためと推測する。CPU時間が約45%になったので、CI でも、20分を切る見込み(**推測。未計測**)。

### テストファイル単位の時間(上位。単独。前 → 後)
前は `7c7dd27`、後は ADR 0105 の変更後。実時間は12並列の差分テストの子プロセスを含む。

| ファイル | 前 実時間 | 前 CPU | 後 実時間 | 後 CPU |
|---|---|---|---|---|
| sh2_parser_corpus_test | 295秒 | 3477秒 | 76秒 | 795秒 |
| sh2_parser_mutation_test | 145秒 | 1688秒 | 39秒 | 411秒 |
| sh2_lexer_corpus_test | 128秒 | 1447秒 | 51秒 | 415秒 |
| sh3_generics_mutation_test | 91秒 | 946秒 | 79秒 | 738秒 |
| sh3_struct_enum_mutation_test | 85秒 | 839秒 | 76秒 | 689秒 |
| sh3_loader_mutation_test | 77秒 | 821秒 | 59秒 | 601秒 |
| sh3_defer_block_mutation_test | 75秒 | 821秒 | 57秒 | 606秒 |
| sh3_collections_mutation_test | 65秒 | 594秒 | 56秒 | 464秒 |
| sh3_verify_diff_test | 74秒 | 584秒 | 45秒 | 165秒 |
| sh3_host_diff_test | 118秒 | 547秒 | 110秒 | 334秒 |
| sh2_lexer_mutation_test | 46秒 | 507秒 | 16秒 | 144秒 |
| sh3_defer_block_diff_test | 66秒 | 409秒 | 41秒 | 136秒 |
| sh3_struct_enum_diff_test | 74秒 | 405秒 | 50秒 | 142秒 |
| sh3_generics_diff_test | 56秒 | 381秒 | 38秒 | 143秒 |
| sh3_collections_diff_test | 59秒 | 379秒 | 35秒 | 124秒 |
| sh3_loader_diff_test | 66秒 | 357秒 | 42秒 | 121秒 |
| sh3_verify_mutation_test | 83秒 | 345秒 | 43秒 | 290秒 |
| sh3_host_mutation_test | 35秒 | 335秒 | 26秒 | 251秒 |
| sh3_core_diff_test | 42秒 | 296秒 | 25秒 | 123秒 |
| sh2_parser_back_half_test | 30秒 | 243秒 | 8秒 | 16秒 |

上位20件の合計 CPU は 約15,400秒 → 約6,700秒。他の主なファイル(前 → 後): diff_short_cli_test 211 → 74秒、sh2_completion_test 197 → 114秒、sh2_lexer_cli_test 135 → 10秒、sh2_parser_expectations_test 93 → 7秒、sh2_parser_bounds_test 75 → 23秒(いずれも CPU)。sh2_main_cli_test(33秒)・lbc_cli_test(31秒)は、別プロセスで本物の CLI を動かす検査で、変えていない。この表に無い約270ファイル(別プロセスで CLI を動かす検査など。変えていない)の CPU は、全体との差で、前 約4300秒 → 後 約1900秒(全体の実行時の競合による CPU 時間の増えを含む。単独の値の合計は前 16196秒・後 7290秒)。

SH3 の各スライス(単独。CPU時間。前 → 後。差分 + 変異): core 296 + 331 → 123 + 256、collections 379 + 594 → 124 + 464、struct_enum 405 + 839 → 142 + 689、generics 381 + 946 → 143 + 738、loader 357 + 821 → 121 + 601、defer_block 409 + 821 → 136 + 606、host 547 + 335 → 334 + 251、verify 584 + 345 → 165 + 290。SH3 全体: 約8400秒 → 約5200秒。docs テストは各0.4秒(無視できる)。

### 時間が増えた原因の切り分け
- **C1 を起こす1回が、約4倍に伸びた**(支配的)。`compiler/main.lm` が約12000行になり、`.lbc` が約7.4MB になった。`luma exec <c1.lbc>` の1回(`ast examples/functions.lm`)は約0.97秒(#84 の記録では約0.25秒)。内訳: 読込み(`Serializer.decode`)0.33秒 + 検証 0.24秒 + `VM#run` が実行前に行う2回目の検証 0.24秒 + 実行 約0.1秒 + ruby の起動 0.05秒。実行そのものは、入力の大きさにあまり依らない(ほとんどの入力で、起動費用が支配的)。差分テストは C1 を数千回起こす(Parser コーパスだけで、`ast`・`tokens` の C1 を1120回。1回の平均は、並列時で2.5秒)。
- **C1 のビルドの重複は小さかった**(Issue の仮説は外れ): C1 のビルド(C0 で `compiler/main.lm` を `build`)は1回約1.7秒で、全テストで約40回(プロセスごとに1回。約70秒)。
- **変異テスト**: 1件あたり、変異した C1 のビルド(C0。約1.75秒)+ 変異した C1 の実行(約1.24秒)= 約3.0秒が下限(SH3 の変異 約570件 → 約1700秒。競合なしの値)。変異ごとに C1 が違うので、ビルドも C1 の読込みも共有できない。Lexer・Parser の変異テストは、これに加えて、変異の中の12並列の比較が不一致の打ち切りを効かせず(手がかりの2件×2形態を全て走らせていた)、1件あたり約25秒の CPU を使っていた。
- **一時ディレクトリの残り**: 変異ごとの `c1.lbc`(約7MB)を入れる `Dir.mktmpdir`(名前もブロックも無い)が残った(例: `test/integration/sh2_parser_mutation_test.rb`。`TMPDIR` を空の場所へ向けて C1 を作るテストを1件走らせると、1件残ることを確認した)。
- **スロットの待ち**: 待つスレッドが全スロットのロックファイルを 0.01 秒おきに開いていた(sys 時間 約10%)。
- **作業量以外**: 全テストの実時間は CPU 時間で決まっていた(CPU使用 約1175% = 12スレッドを使い切る)。並列度や分割の順序を変えても(SH3 のファイルを先頭へ並べる案を試した。13分52秒で、変わらず)、実時間は縮まない。縮める手段は、作業量(C1 を起こす回数×起動費用)を減らすことだけだった。

### 採用した変更(効果を測定で確かめたもの)
1. **差分・変異テストの C1 を常駐させる**(`DiffHarness::C1Pool`、`test/c1_worker.rb`。ADR 0105): C1 の .lbc の読込みと検証を1回にし、要求ごとに `luma exec` と同じ経路で実行する。1回の C1 は、約0.97秒 → 約0.1〜0.35秒(読込みの 0.33 + 検証 0.24 は常駐の起動時の1回だけ。2回目の検証は同じ program に限って省く)。効果(単独の CPU): Parser コーパス 3477 → 795秒、Lexer コーパス 1447 → 415秒、SH3 の差分 約3400 → 約1300秒。**結果は本物の `luma exec` と同じ**(`C1PoolTest`)。
2. **変異テストの比較を、変異の中では順に**(Lexer・Parser の変異): 不一致で打ち切れる。Parser の変異 1688 → 411秒、Lexer の変異 507 → 144秒(1と合わせた値)。
3. **一時ディレクトリを残さない**: `Scratch`(終了時に消す)かブロック形式へ。全テストの実行後に、この実行が作った `luma-*`・`d2026*` が `/tmp` に残らないことを確認した(実測)。
4. **スロットの待ちを 0.01 → 0.05 秒へ伸ばす**(待つスレッドが多いときの CPU の浪費)。

### 検出力が落ちていない根拠
| 変更 | 同じである理由 |
|---|---|
| 常駐の C1 | 結果(stdout・stderr・終了コード)が本物の `luma exec` と一致することを、通常・診断・不正な呼出し・検証に落ちる .lbc(`LUMA-V...`)・読めない .lbc・壊れた .lbc、同時の要求・間に失敗を挟む要求で検査(`test/unit/c1_pool_test.rb`)。実行のたびに VM・Heap・Host::Fds は新しい。検証していない program は検証を省かない。常駐が起こせない・落ちたときは、その要求を本物の `luma exec` でやり直す。全テスト(差分・変異を含む)が、常駐の C1 で、前と同じ件数で合格(4329 runs、失敗0) |
| 変異の中を順に | 検出の定義(基準が全件一致で、不一致が増えた)と、手がかりで検出できなければ全入力へ広げる動作は同じ。変異全件(Lexer 12・Parser 前半17・後半18・SH3 の全登録簿)が、変異ごとのテストで引き続き検出される(全件合格) |
| 一時ディレクトリ | 作る場所を `Scratch`・ブロックにしただけ |
| スロットの待ち | 同時数の上限(JOBS)は同じ。待ちの伸びだけ |

### 仕様の項目 → テスト(Issue #87 の受け入れ条件)
| 受け入れ条件 | テスト・測定 |
|---|---|
| テストファイル単位の測定(上位20件)と、SH3 の各スライス・全体の時間の追記 | 上の表(`LUMA_TEST_JOBS=1 LUMA_TEST_FILES=...` の単独実行。測定のスクリプトはリポジトリに入れていない) |
| 増え方の原因の切り分けの記録 | 上の「時間が増えた原因の切り分け」 |
| 効果が測定で確かめられた案の実装(C1 のビルドの共有・変異の絞り込み・最大の C1 差分テストの並列化) | C1 のビルドの共有は、重複が小さい(約70秒)ので実施しない。変異の絞り込みは、既存の手がかり(#84)を効かせた(変異の中を順に)。最大の C1 差分テストは、C1 を常駐させて作業量を減らした(並列度は CPU で頭打ち) |
| 検出力を落とさない | `C1PoolTest#test_pool_results_equal_real_exec_results`・`#test_verifier_rejected_lbc_is_rejected_exactly_as_real_exec_does`・`#test_missing_or_invalid_lbc_falls_back_to_real_exec_result`・`#test_repeated_and_interleaved_requests_do_not_leak_state`・`#test_concurrent_requests_match_sequential_results`。変異テスト全件の検出(既存の `SH2LexerMutationTest`・`SH2ParserMutationTest`・`SH3*MutationTest` の変異ごとのテスト) |
| 全テストの時間を測定で示せる分だけ短縮 | 1743秒 → 836秒(上の表)。CI は未計測 |
| 固定 seed・一時ディレクトリ・偽時計・実行順序に依存させない | 既存の設定を変えていない(固定 seed 42、`Scratch`・一時ディレクトリ。常駐の結果は要求ごとに独立) |
| 一時ディレクトリを残さない(後始末を検査するテスト) | `C1PoolTest#test_no_test_file_creates_anonymous_temp_dirs_without_cleanup`(静的)・`#test_c1_building_test_leaves_nothing_in_tmpdir`(`TMPDIR` を空の場所へ向けた実測)・`#test_close_terminates_every_worker`(常駐プロセスを残さない) |

### 残りの案(この Issue では実施しない)
- **案3(再掲)**: C1 の `ast`・`build` を複数ファイル1プロセスで処理する入口。常駐の C1 で、起動費用はほぼ消えたので、効果は小さくなった(要再測定)。
- **変異ごとの C0 ビルド**(約1.75秒 × SH3 の約570件。CPU の約3割): 変異した1ファイルだけを作り直せない(C0 は全ファイルをコンパイルする)。C0 の高速化は `lib/` の変更なので範囲外。
- **夜間 CI の分割**(ADR 0090 の案5): ユーザーの判断待ち。この Issue でも採らない。
- **CI の実測**: 変更後の最初の CI の所要時間を、この表の「CI は未計測」へ書き足す。

## Issue #105: 変異ごとの C0 ビルドの短縮(ADR 0116・0117)
根拠: Issue #105、[ADR 0116](adr/0116-resident-c0-build-for-mutation-tests.md)(承認済み。2026-12-29、luma-cycleが自動承認)、[ADR 0117](adr/0117-incremental-build-proposal.md)(提案のみ)。`lib/`・`compiler/`・`docs/spec/` は変えない。

### 測定(段階1)
- 日付: 2026-12-29。Ruby 4.1.0、機体は12スレッド。**全テストの前後の測定は、他のエージェントが同じ機体で動いていたため(load average 約6〜18)、実時間の差は目安**。CPU時間(user+sys)を併記する。
- `luma build compiler/main.lm`(1.77秒、約14000行・約36ファイル)の内訳: 読込み(Lexer+Parser)0.51秒、型検査0.31秒、コード生成0.22秒、直列化(`Serializer.dump`)0.75秒、書出し0.01秒、起動 約0.05秒。**C0 は変異しない**(変異するのは compiler/ の1ファイルだけ。同じ入力から同じ .lbc。ADR 0068)ので、変わるのは約36ファイル中の1ファイルの構文解析だけ。型検査・コード生成・直列化は全体を通る処理で、`lib/` を変えずには部分的に再利用できない(ADR 0117 に案)。
- 効かなかった案: GC の設定(変化なし)、`--zjit`(遅い。1.95秒)、新しいプロセスでの `--yjit`(約10%。1.64秒)。

### 採用した変更(段階2)
常駐の C0 ビルダ(`DiffHarness::C0BuildPool`、`test/c0_build_worker.rb`)で、ruby の起動・lib の読込みを1回にし、YJIT を有効にし、変えていないファイルの構文解析(AST)を使い回す。結果の .lbc はバイト列まで本物の `luma build` と同じ。

| 測定 | 前(`LUMA_C0_WORKERS=0`。従来の別プロセスの `luma build`) | 後(既定。子プロセスごとに常駐4) |
|---|---|---|
| 変異1件の C1 のビルド(Lexer の12件の平均) | 約1.75秒 | 0.83秒(−53%) |
| 変異1件の C1 のビルド(SH3 の collections・generics の132件の平均。常駐のピークRSS 275MB) | 約1.75秒(同じ機体の単独の測定) | 0.97秒(−45%) |
| `sh3_collections_mutation_test` 単独(65 runs) | 実時間 69秒、CPU 458秒 | 実時間 64秒、CPU 306秒(−33%) |
| 全テスト(同じ木、同じコマンド) | 実時間 1190秒(19分50秒)、CPU 10772秒 | 実時間 1143秒(19分03秒)、CPU 9548秒(−11%) |
| runs / assertions | 4471 / 76070、失敗0・エラー0・skip 0 | 4471 / 76070、失敗0・エラー0・skip 0(新規テスト8件を含む。前も同じ木なので同数) |

- 全テストの実時間の差が小さいのは、(a) 全体の実時間は機体の CPU で頭打ち(CPU使用 約830〜900%)で、CPU時間の約11%減が、そのまま実時間の約4%減にしか出ていない、(b) 測定中の他の負荷(load average 約6〜18)が変動した、ため。**実時間の短縮は、測定の誤差の範囲内かもしれない。確かに言えるのは、CPU時間の約11%減と、変異のビルドそのものの約45〜53%減**。全テストを伸ばしていない(目標: 約17〜19分を伸ばさない)ことは確認した。
- 常駐の数を増やしても(8)、単独のテストの実時間は変わらなかった(64秒 → 62秒)。メモリを抑えるため、既定は子プロセスごとに4。
- 検出力: 変異した C1 の .lbc がバイト列まで同じなので、検出の結果は変わらない。検出の定義・手がかり・登録簿は変えていない。全件(変異テストを含む)が前と同じ件数で合格。

### 仕様の項目 → テスト(Issue #105 の受け入れ条件)
| 受け入れ条件 | テスト |
|---|---|
| 常駐の C0 の結果が本物の `luma build` と同じ(.lbc のバイト列・stdout・stderr・終了コード) | `C0BuildPoolTest#test_pool_build_is_byte_identical_to_real_build_for_the_baseline`・`#test_pool_build_of_mutants_is_byte_identical_and_reverts_cleanly`・`#test_pool_build_failure_is_reported_exactly_as_real_build_does`・`#test_concurrent_builds_match_real_build` |
| 状態が漏れない(変異の後で元に戻しても同じ) | `#test_pool_build_of_mutants_is_byte_identical_and_reverts_cleanly` |
| 常駐は使い回され、使わない設定は本物の `luma build` | `#test_workers_are_reused`・`#test_size_zero_uses_real_build` |
| 一時ディレクトリ・プロセスを残さない | `#test_close_terminates_every_worker`、既存の `C1PoolTest#test_no_test_file_creates_anonymous_temp_dirs_without_cleanup`・`#test_c1_building_test_leaves_nothing_in_tmpdir` |
| `lib/` の挙動を変えない | `#test_lib_has_no_test_only_cache_hooks`(静的)、`git diff` に `lib/` が無いこと |
| 変異テスト全件の検出・テストを弱めない | 既存の変異テスト全件が合格(上の全テスト) |

### 残りの案(この Issue では実施しない)
ADR 0117: 直列化(0.75秒)の差分化、型検査・コード生成の関数単位の使い回し、`Loader` への構文解析の使い回しの入口。いずれも `lib/` の変更を伴う。

## Issue #104(ADR 0109)で足したテスト
`test/integration/c1_scale_test.rb`(C1 の増え方の回帰テスト)は、C0 の VM で、compiler/ の Json 整形器と定数表を小さく動かす3件(各1秒未満)と、C1 の `build` を関数8個・16個で動かす1件(約10秒。C1 の .lbc は `S.build_c1` のキャッシュを使う)。壁時計ではなく、命令数と確保した文字列のバイト数で検査する。C1 の `compiler/main.lm` の木全体(約585M 命令、約44分)は通常のテストに入れない(`bench/c1_scale.rb` で測る。`docs/selfhost/c1-scale.md`)。

## Issue #105(追加範囲): Verifier の差分・変異テストの短縮(ADR 0118)
根拠: Issue #105 の範囲の追加(#81 のマージで増えた約5分)、[ADR 0118](adr/0118-yjit-in-resident-c1-worker.md)(承認済み。2026-12-29、luma-cycleが自動承認)、ADR 0105・0116。

### 計測の条件
- 日付: 2026-12-29。基準: `main` の `037a80a`(ADR 0116 まで)に、`test/unit/sh3_verify_time_invariants_test.rb`(新規)だけを足した木。機体: 12スレッド(6コア)、Ruby 4.1.0。計測の前に `uptime` と `ps` で、無関係の重い処理が無いことを確認した(開始時の load average 約1)。実時間と、CPU時間(user+sys)を併記する。単独の値は `LUMA_TEST_JOBS=1 LUMA_TEST_FILES=<絶対パス> ruby -Ilib:test test/run.rb`。
- 全テストの前後: 同じコマンド `bundle exec ruby -Ilib:test test/run.rb`。「前」は `test/c1_worker.rb` を `037a80a` のままにした木(新規のテスト2件のうち、YJIT と ADR の検査が失敗・エラーになる。他は同じ)。

### 内訳(前。単独)
| ファイル | 実時間 | CPU(user+sys) | 内訳 |
|---|---|---|---|
| sh3_verify_full_diff_test | 156秒 | 786秒 | 全入力の C1 の `verify` が支配的: corpus 524件 60秒 + C0 が作った .lbc 242件 85秒。C1 は1件 約0.46秒(約3KB)。C0 の `verify`(同じプロセス)は524件で 0.15秒、C1 のビルド(常駐 C0)は約1.8秒 |
| sh3_verify_full_mutation_test | 114秒 | 424秒 | 基準 116入力の比較(直列)が約50〜80秒。変異は C1 側73件(ビルド 約0.9秒 + 常駐の起動 約0.7秒 + 入力 約0.4秒/件)・C0 側44件(別の ruby 起動 約0.12秒/件) |
| sh3_verify_mutation_test | 30秒 | 125秒 | 同じ形(基準 41入力、変異 C1 側38件・C0 側10件) |

### 採用した変更と、前後
| 変更 | 内容 |
|---|---|
| 常駐の C1 を YJIT で動かす(ADR 0118 決定1) | `test/c1_worker.rb` の起動直後に `RubyVM::YJIT.enable`(使えない構成では何もしない) |

| ファイル(単独) | 前 実時間 | 前 CPU | 後 実時間 | 後 CPU |
|---|---|---|---|---|
| sh3_verify_full_diff_test | 156秒 | 786秒 | 104秒 | 499秒 |
| sh3_verify_full_mutation_test | 114秒 | 424秒 | 89秒 | 315秒 |
| sh3_verify_mutation_test | 30秒 | 125秒 | 27秒 | 117秒 |

| 全テスト | 実時間 | CPU時間(user+sys) | runs / assertions |
|---|---|---|---|
| 前(`037a80a` + 新規テスト) | **957.9秒(15分58秒)** | 8639 + 503 = 9142秒 | 4552 / 76554 |
| 後(ADR 0118。最終の木) | **673.1秒(11分13秒)** | 6642 + 581 = 7223秒 | 4553 / 76556、失敗0・エラー0・skip 0(ADR 0118 の作成前の実行は 697.1秒・CPU 7043秒) |

実時間は **30%減**(958 → 673秒)、CPU時間は **21%減**(9142 → 7223秒)。目標(約12〜14分)に達した(11分13秒)。CI(`ubuntu-24.04`)の所要時間は未計測。

### 検出力が落ちていない根拠
実行するテストの集合は同じ(runs・assertions が前後で一致)。入力 524件(F)・117件(V)、`SHAPES` の全命令、V001〜V018・B002〜B004、変異の登録簿(73+44、38+10)の下限は、`test/unit/sh3_verify_time_invariants_test.rb` が固定する。YJIT は実行結果を変えない(`C1PoolTest` が本物の `luma exec` と比べる。変異テストは全件検出のまま合格)。

### 試して採らなかった案(測定。ADR 0118)
| 案 | 結果 |
|---|---|
| YJIT を最初の4件の後で有効にする | 変異テストの CPU 315秒 → 377秒(悪化) |
| 基準の比較を並列にする | 実時間 89秒 → 50秒、CPU 315秒 → 374秒(増える。全テストは CPU で決まる) |
| 基準の C1 の結果を、別プロセスのテストファイルの間で共有する | 重なりは約157入力(約50秒の CPU。全体の0.7%)。見送り |

### 残りの案(`lib/`・`compiler/` の変更を伴う。実装せず、ADR 0118 に提案)
Luma 製の JSON 読込み(`jread.lm`)・Verifier の VM 上のコスト、VM の命令ディスパッチ(#90)、C0 のビルド(ADR 0117)。
