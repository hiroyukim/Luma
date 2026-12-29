# 依存関係

確認したRuby版: 4.1.0(2026-12-29。以前は3.2.3。3.2.3での再確認は未実施で、4.1.0への移行後に3.2.3で動くかは未確認)

## 言語本体(bin/, lib/, stdlib/)

| require名 | 用途 | 区分 | 直接依存 |
|---|---|---|---|
| `json` | `luma tokens --json` の出力 | Ruby標準ライブラリ | lib/luma/cli.rb |
| `io/console` | 端末の制御: `host_term_raw`(`IO#raw!`・`IO#cooked!`・`IO#console_mode`)・`host_term_size`(`IO#winsize`)。`host_poll` は `IO#wait_readable`(Ruby 本体)。実の IO を渡されたときだけ遅延して読む(ADR 0107・0113・0115) | Ruby標準ライブラリ(拡張ライブラリ `io/console.so`。**default gem**。公式の標準ライブラリ情報 https://docs.ruby-lang.org/en/4.1/standard_library_md.html の "Default gems" の "Extensions" に掲載。2026-12-29 に WebFetch で確認。bundled gem ではない。確認した Ruby 版: 4.1.0) | lib/luma/host/terminal.rb(他の lib/ は読み込まない) |

他のlib/配下はrequire_relativeのみで、標準ライブラリの追加依存はない(2026-12-29確認、Ruby 4.1.0)。`io/console` は `lib/luma/host/terminal.rb` だけが読む(Issue #102)。

`io/console` の確認(CLAUDE.md 3節、Issue #102、ADR 0115): 配布区分は、Ruby 公式ドキュメントの標準ライブラリ一覧(4.1 版)で default gem の拡張として確認した。default gem という形態だけで認定せず、この環境(Ruby 4.1.0)で `--disable-gems` でも `require "io/console"` が拡張 `io/console.so` を読むこと(`test/integration/host_term_disable_gems_test.rb`)、`IO#console_mode`・`#console_mode=`・`#raw!`・`#cooked!`・`#winsize` が使えることを実測した。FFI・独自C拡張・gem は使わない。**未検証**: 実端末(人間の入力)・`SIGWINCH`・`SIGTSTP`・`SIGHUP`・他の OS(macOS・Windows)での挙動。擬似端末(`PTY`)での手元の実験(下記 ADR 0115)は、テストに入れていない。

`--disable-gems` で `tokens`、`tokens --json`、`ast`、`run`、`build`/`exec`/`disasm`/`verify` が動くことを確認した(Ruby 4.1.0)。`--disable-gems` で `io/console`・`open3`・`digest/sha2`・`json`・`tmpdir`・`set` がrequireできることも4.1.0で確認した(本体が読むのは `json` のみ。他はテストと道具)。4.1.0同梱のjsonは `JSON.pretty_generate([])` が `[]` を返す(3.2.3同梱の2.6系は `[\n\n]`)。本体は開発gem、`bundler/setup`、`Bundler.require` を読み込まない。

`luma native` / `luma native-asm`(Issue #108、ADR 0121・0122)は、新しい標準ライブラリの依存を足さない。命令エンコーダ・ELF 書出しは `Array#pack` と `File.binwrite`(Ruby 本体)だけで書き、外部のアセンブラ・リンカ・libc・LLVM・FFI・逆アセンブラを使わない(`readelf`・`objdump` は開発者が手元で照合に使っただけで、テストの前提ではない)。生成した実行ファイルの起動は OS の `execve` で、テストは `open3`(テスト側)で行う。`--disable-gems` で生成できることをテストで検査する。

## 開発gem(Gemfile の `group :development, :test`)

| gem | 用途 | 指定 | Gemfile.lockで解決した版 |
|---|---|---|---|
| minitest | テスト基盤 | ~> 5.16 | 5.27.0 |
| rake | タスク起動補助(現時点でRakefileなし。CIでも未使用) | ~> 13.0 | 13.4.2 |
| rubocop | 静的検査 | ~> 1.60 | 1.93.0 |

rubocopの推移依存(parser, prism, ast 等)はRuboCop用であり、Lumaの構文解析には使わない。開発gemは4.1.0で `bundle config set --local path vendor/bundle` のうえ `bundle install`(Gemfile.lockは変更なし。minitest 5.27.0、rubocop 1.93.0、json 3.3.2、prism 2.3.0を4.1.0で導入・動作確認)。テスト側のみ `test/` で `open3` / `rbconfig` / `tmpdir` / `json` を使う。

## CI

`.github/workflows/ci.yml` の `quality` ジョブはGemfile.lock基準(`bundler-cache`)、`smoke` ジョブはbundlerを使わず `--disable-gems` で本体を実行する。Rubyは `.ruby-version`(4.1.0)に合わせる。setup-rubyのREADMEは「all versions from 2.3.0 until 4.1.0」を挙げるが、ubuntu-24.04で4.1.0のビルドが実際に提供されるかは未確認。CIはまだ実際のGitHub上では未実行(CIは未確認。ローカルでは同等コマンドのみ確認)。

## Ruby 3.2.3 と 4.1.0 の速度(2026-12-29、同一マシン、測ったものだけ)

`ruby bench/run.rb`(runs=3、ファイルごとの最小秒数)と、`bench/workloads/fib.lm` の `fib(21)` を `fib(30)` にして1ファイルを `luma run` した実測。

| 項目 | 3.2.3 | 4.1.0 | 4.1.0 + `--yjit` |
|---|---|---|---|
| fib(21)(bench) | 0.410s | 0.395s | 0.278s |
| loop(bench) | 0.699s | 0.713s | 0.492s |
| examples 1本(起動主体) | 約0.063s | 約0.043s | 0.04〜0.37s(起動が遅く、悪化) |
| fib(30)(1回約26秒) | 26.3s | 25.8s | 14.7s |
| テスト全体(4332件) | 前回約14分 | 12分00秒(壁時計) | 未測定 |

- 4.1.0 の既定は3.2.3とほぼ同等(VM本体の実行は±3%、プロセス起動は約3割短縮)。
- YJITは長い実行(fib(30))で約43%短縮した。短い実行(examples)では起動時のコストで悪化した。既定の有効化はしていない。
- 実行環境が他の負荷と共有されていないことは確認したが、測定は各設定で1〜3回で、統計的な検定はしていない。
