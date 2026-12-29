# ADR 0115: `io/console` の配布区分の確認と、端末の元の状態への復帰(Issue #102)

日付: 2026-12-29 / 状態: **承認済み(2026-12-29、luma-cycleが自動承認。ユーザー委任。全テスト4553 runs 0 failures、RuboCop、性能比1.03/1.01を確認。Issue #102 の実装担当の判断。後から覆せる)**。根拠: CLAUDE.md 3節(標準ライブラリの認定は、配布形態だけで行わない)、ADR 0107「候補の比較」・未決6、ADR 0113。

## 配布区分の確認(ADR 0107 未決6)
- 公式情報: Ruby 公式ドキュメントの標準ライブラリ一覧 `https://docs.ruby-lang.org/en/4.1/standard_library_md.html`(2026-12-29 に WebFetch で取得)の "Default gems" の "Extensions" に、`IO.console`(`ruby/io-console`)が載っている。bundled gem ではない。参考(公式ではない一覧)として、`stdgems.org` は Ruby 4.1.0 の default gem に `io-console 0.9.6` を載せている。
- この環境(Ruby 4.1.0)の実測: `--disable-gems` でも `require "io/console"` が拡張 `.../x86_64-linux/io/console.so` を読む。`IO#raw!`・`#cooked!`・`#winsize`・`#console_mode`・`#console_mode=`・`#tty?` が使える。
- 結論: Ruby 公式の標準拡張として `lib/luma/host/terminal.rb` だけで読む。外部 gem・FFI・独自C拡張ではない。`docs/dependencies.md` に記録した。
- 未確認: Ruby 3.2.3 での `io/console` の配布区分の公式情報(ADR 0107 の表では 3.2.3 でも `--disable-gems` で読めた)。他の OS。

## 「開始前の状態へ戻す」は、`cooked!` では足りない(実験)
2026-12-29、擬似端末(`PTY.open`。**テストには入れない**。手元の実験)で、Ruby 4.1.0 の `io/console` を確かめた。

| 操作 | `stty -g` の結果 |
|---|---|
| `raw!` → `cooked!` | **元の状態と異なる**(`brkint`・`istrip`・`echonl` などが標準の cooked の値になる) |
| `saved = console_mode` → `raw!` → `console_mode = saved` | **元の状態と一致** |
| `raw { }`(ブロック形式) | 元の状態と一致(だが、呼出しをまたげない) |
| 非 TTY(`/dev/null`)の `console_mode` | `Errno::ENOTTY` |

そこで `Host::Terminal` は、`console_mode` を持つ IO では、最初の `raw!` の前に保存し、`cooked!`(`host_term_raw(fd, 0)`・安全網)で書き戻す。`console_mode` を持たない IO(偽IO)は、`cooked!` を呼ぶ。保存は最初の `raw!` の1回だけ(冪等な2重呼出しで上書きしない)。ADR 0107 の「`on=0` で、開始前の状態へ戻す」を、実の端末で満たすための選択。

## 未検証
実端末(人間の入力)での挙動、`SIGWINCH`・`SIGTSTP`・`SIGHUP`、他の OS。擬似端末の実験は1回の手元の確認で、再現手順をテストにしていない(ADR 0107: 擬似端末はテストに使わない)。
