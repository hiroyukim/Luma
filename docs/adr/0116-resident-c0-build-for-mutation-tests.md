# ADR 0116: 変異テストの C1 のビルドを、常駐の C0 と構文解析の使い回しで縮める(Issue #105、暫定)

日付: 2026-12-29 / 状態: 承認済み(2026-12-29、luma-cycleが自動承認。ユーザー委任。全テスト4553 runs 0 failures、RuboCop、性能比1.03/1.01を確認。常駐の C0 ビルダ `C0BuildPool` と、その中だけの `Loader#parse` の結果の使い回し)。根拠: Issue #105、ADR 0105(常駐 C1)、ADR 0090(テスト時間の短縮)、ADR 0076(C0/C1 差分テスト基盤)、ADR 0068(決定的な .lbc)、CLAUDE.md 4節(必須テストを削らない・固定seed・一時ディレクトリ)。仕様(`docs/spec/`)・`lib/`・`compiler/` は変えない。測定は [docs/test-time.md](../test-time.md)。

## 問題
変異テストは、変異ごとに compiler/(約14000行・約36ファイル)を C0 の `luma build` で .lbc にして C1 を作る。SH3 の変異は約570件、Lexer・Parser の変異と合わせて約620件で、1件約1.75秒(ADR 0105 の後は、これが変異1件の時間の約半分)。

## 測定(段階1。他に重い処理が無いこと、`pgrep` と load average で確認)
`luma build compiler/main.lm` の1回(1.77秒)の内訳(同じ手順を1プロセスの中で時間を測った値):
| 段階 | 時間 |
|---|---|
| ruby 起動 + lib 読込み | 約0.05秒 |
| 読込み(Loader: Lexer + Parser、約36ファイル) | 0.51秒 |
| 型検査 | 0.31秒 |
| コード生成 | 0.22秒 |
| 直列化(`Serializer.dump`、JSON 8.5MB) | 0.75秒 |
| .lbc の書出し | 0.01秒 |

- **C0 は変異しない**: 変異するのは compiler/ の Luma ソース1ファイルだけで、C0(`lib/`)は同じ。同じ入力からは、同じ .lbc(ADR 0068)。変異ごとに違うのは、36ファイル中1ファイルだけ。構文解析の結果(AST)は、変えていないファイルでは同じ。
- 型検査・コード生成・直列化は全体を通しての処理で、`lib/` を変えずに部分的に再利用できない(変異は型・コード・.lbc のどこにでも効く)。
- 効かなかった案(測定): GC の設定(`RUBY_GC_HEAP_INIT_SLOTS` 等)は変化なし、`--zjit` は遅い(1.95秒)、`--yjit` は新しいプロセスでは約10%(1.64秒)。常駐した同じプロセスの繰り返しでは、YJIT なしで 1.7秒のまま、YJIT ありで 1.2〜1.3秒。

## 決めたこと(検出力を落とさない範囲。テストの削除・skip・弱体化はしない)
1. **C0 を常駐させる**(`DiffHarness::C0BuildPool`、`test/c0_build_worker.rb`): C1 のビルド(`C1Build.build_uncached`)は、別プロセスの `luma build` の代わりに、常駐の Ruby プロセスの中で本物の `Luma::CLI` の `build` を動かす。ruby の起動と lib の読込みが1回になり、YJIT を有効にする(長く生きるので、効く)。結果([stdout, stderr, 終了コード]と .lbc のバイト列)は、本物の `luma build` と同じ(`C0BuildPoolTest`)。常駐が起こせない・要求の途中で落ちたときは、その要求を本物の `luma build` でやり直す。
2. **変えていないファイルの構文解析を使い回す**: 常駐の中だけで、`Luma::Loader#parse`(private)に `CachedParse` を前置し、`[SourceFile の id, パス, 本文]` ごとに AST を覚える(約100件。使われていない古いものから捨てる。毎回使う変えていないファイルは残る)。AST は不変で、同じ id・パス・本文からは同じ AST になる。構文エラーは覚えない。変異したファイルだけが、新しく解析される。
3. 同時に動かす数は従来どおりプロセスをまたぐスロット(`PROCESS_SLOTS`)で止める。常駐の数は、テストファイルを分けた子プロセスごとに既定4(`LUMA_C0_WORKERS`。0で使わず、従来の別プロセス)。1つは約150〜275MB(構文解析の表を含む)。終了時(`Minitest.after_run`・`at_exit`)と、標準入力が閉じたときに終わる(孤児を残さない)。
4. 出力の .lbc の置き場所・決定的な出力・一時ディレクトリの後始末(`Scratch`)は変えない。

## 検出力が落ちていない根拠
変異の検出は、変異した C1 の .lbc の実行結果と C0 の比較で決まる。その .lbc が、本物の `luma build` と**バイト列まで同じ**なので(基準・変異2種の .lbc、診断の2種、繰り返し、変異の後で元に戻したとき、並列の要求を、`C0BuildPoolTest` が本物の `luma build` と比べる)、検出の結果は変わらない。検出の定義・手がかり・全入力への広げ方・変異の登録簿は変えていない。

## ADR にない判断(暫定判断。ユーザー承認待ち)
- 差分・変異テストの C0 のビルドが、別プロセスの `luma build` ではなく、常駐プロセスの中の同じ `Luma::CLI` で動く(ADR 0105 の C1 の常駐と同じ性格)。CLI の入口そのものは、別プロセスで検査する従来のテスト(`lbc_cli_test` 等)が引き続き覆う。
- 常駐の中だけで `Luma::Loader` に `CachedParse` を前置する(テスト専用。`lib/` は変えない)。`lib/` に同名・同種の差し替えが無いことを `test_lib_has_no_test_only_cache_hooks` が検査する。
- YJIT を常駐の中で有効にする(使えない構成では何もしない)。

## 影響
- 変更: `test/diff_harness.rb`(`C0BuildPool`、`C1Build.build_uncached`)、`docs/test-time.md`。追加: `test/c0_build_worker.rb`、`test/unit/c0_build_pool_test.rb`、ADR 0116・0117。
- メモリ: 常駐の数×約150〜275MB(既定: 子プロセスごとに最大4。全体の上限は子プロセスの数による)。メモリが足りない機体は `LUMA_C0_WORKERS` を下げるか 0 にする。
