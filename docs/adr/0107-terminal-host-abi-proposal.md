# ADR 0107: 端末制御の Host ABI(vi 風エディタ用)の案(Issue #89 段階1、案)

日付: 2026-12-28 / 状態: **承認済み(2026-12-29 にユーザーが「候補Aで進めて」と承認。決定は候補A(3呼出し)と「推奨」節の1〜6。ユーザーが細部を指定していないため、推奨の細部は暫定判断。未決1〜5は推奨の暫定のまま、6〜8は実装 Issue で確かめる)**。 `docs/spec/` は編集しない(承認後に、実装 Issue と同時に `self_hosting.md` 5節・6節へ反映する)。決定は暫定判断として記録し、後から覆せる。根拠: `docs/spec/self_hosting.md` 5節・6節・8節、ADR 0065(戻り値は `Int`、負が失敗)・0066(fd 操作と偽I/O)・0067(引数)・0073(`host_exit`、`defer` を走らせない)・0079(構造体は不変)、Issue #89・#91・#96・#97・#98。
(番号について: 作業時点の次の空き番号は 0104 だったが、別ブランチが 0104・0105 を使ったため、マージ時に 0107 へ付け替えた。可変状態の案は 0106。)

## 背景
今の Host ABI は、fd 操作(`host_open`・`host_read`・`host_write`・`host_close`)・`host_args`・`host_exit`・取り出し関数だけで、対話端末の制御(raw モード、端末サイズ)が無い。Luma で `vi` 風エディタ(#98)を書くには、最小の端末制御が要る。画面の描画列の生成とキー入力の解析は Luma 製の `Std::Terminal`(#96)、偽端末の結合試験基盤は #97 が受け持つ。この ADR は、**Host に何を足すか(OS 操作だけ)**を決める案である。

## 実際に確かめたこと(2026-12-28、この環境)
`io/console`(`require "io/console"`)の `IO#raw`・`IO#raw!`・`IO#cooked!`・`IO#winsize`・`IO#tty?`、`IO#wait_readable` を、小さいスクリプトで確かめた。擬似端末は `script -qec` で用意した(テストには入れない。実 PTY は #97 の範囲外)。

| 確かめた項目 | Ruby 3.2.3(`/usr/bin/ruby`) | Ruby 4.1.0(`~/.rubies/ruby-4.1.0/bin/ruby`) |
|---|---|---|
| `--disable-gems` で `require "io/console"`・`"io/console/size"` が読める | 読めた(`io/console.so` と `io/console/size.rb` が `$LOADED_FEATURES` に入る) | 読めた(同様。gem としては `io-console` が登録されるが、`--disable-gems` でも拡張は読める) |
| `require` 前の `IO#raw` | `NoMethodError`(`require "io/console"` が必要) | 同じ(`NoMethodError`) |
| 非 TTY(`</dev/null`)で `$stdin.raw {}`・`$stdout.winsize` | `Errno::ENOTTY`(`Inappropriate ioctl for device`) | 同じ |
| 非 TTY で `IO.console` | `nil` | `nil` |
| 非 TTY で `IO.console_size`(`io/console/size`) | `[25, 80]`(既定値。失敗しない) | 同じ |
| 擬似端末で `raw { raise }` の後の端末状態(`stty -g` の比較) | ブロック中は変化、例外の後は元に戻る | 同じ |
| 擬似端末の `winsize` | `[0, 0]`(擬似端末の大きさが未設定のため。**0 は「不明」として扱う必要がある**) | 同じ(Hash 表示の形だけ違う) |
| `IO#wait_readable(秒)` | パイプで、データ無しは `nil`、あれば IO を返す。raw 中の端末でも動く | 同じ |

確かめていないこと: 実端末(人間の入力)での挙動、`SIGWINCH`、`SIGTSTP`(Ctrl+Z)、`SIGKILL` 後の端末状態(OS が元に戻さない。後述)、Windows。`docs/dependencies.md` は、確認版が 3.2.3 だけで、4.1.0 は未記載(Ruby の更新の作業と合わせる)。

## 候補(最小の単位)
キー入力は、**新しい読み操作を足さず、既存の `host_read(0, max)` を使う**(部分 read・進捗0・EOF・エラーの区別は、ADR 0065・0066 のまま)。端末に固有なのは、次の3つだけ。

### 候補A(推奨): モードの切替 + サイズ + 入力待ち、の3〜4呼出し
| 操作 | 型 | 規則 |
|---|---|---|
| `host_term_raw(fd: Int, on: Int): Int` | 0=成功、負=失敗 | `on=1` で raw モード(エコー・行バッファ・シグナル文字の解釈を止める)、`on=0` で、**開始前の状態**へ戻す。`on=1` の2重呼出しは、状態を上書きせず、1回目の保存を保つ(冪等)。`on=0` は、raw でないときも成功(冪等)。TTY でない fd は `InvalidInput`(下記) |
| `host_term_size(fd: Int): Int` | 行 × 65536 + 列(0以上)、負=失敗 | 行・列は 1〜65535。ioctl が 0 を返したら(擬似端末など)`0`(不明)。Luma 側が既定の 24×80 にする。2値を1つの `Int` に詰める理由: 取り出し関数を増やさず、保留中の値(ADR 0065)を使わないため |
| `host_poll(fd: Int, timeout_ms: Int): Int` | 1=読める、0=時間切れ、負=失敗 | `timeout_ms` は 0 以上。**時間切れと EOF を区別する**ために、読みと別の呼出しにする(Ruby の `readpartial` は、時間切れの 0 バイトを `EOFError` と区別できないため、`VMIN=0` の読みでは区別できない)。単独の `ESC` と、矢印キーの列 `ESC [ A` を区別するため(#96)に、数十 ms の待ちが要る。fd が EOF のときは 1(次の `host_read` が 0 を返す) |

画面出力は、`host_write(1, bytes)` で ANSI エスケープ列を書く(下記の「画面出力」)。

### 候補B: 1つの汎用呼出し `host_term(fd, op, arg): Int`
`op` で raw・サイズ・poll を切り替える。呼出しの数は最小だが、`op` が実質の関数名になり、型・Verifier・偽Host の契約が `op` ごとに分かれる。Verifier(ADR 0066 の命令の型検査)も、命令を増やすなら結局3つ要る。**採らない**(名前から契約が読めない、教材にしにくい)。

### 候補C: 保護ブロックを Host が持つ `host_term_raw(fd) do ... end`
Host が Luma のクロージャを呼ぶ形。Ruby の `IO#raw { }` の形に一番近いが、Host(Ruby)が Luma の関数値を呼ぶ道が無い(CLAUDE.md 5節: Proc を関数値の代わりにしない)。**採らない**。

### 候補D: 端末を専用の fd として開く `host_open("/dev/tty", ...)`
キー入力と画面を、制御端末の fd で扱える(標準入力がパイプでも対話できる)。しかし `host_open` のパス解決・向き(mode)の意味が変わり、`IO.console` に依存する。vi 風エディタは、標準入出力の端末を使えば足りる。**初版では採らない**(未決に置く)。

### 画面出力: 既存の `host_write` + ANSI(推奨)か、専用呼出しか
| 案 | 内容 | 比較 |
|---|---|---|
| 推奨: 既存の `host_write` | カーソル移動・消去・反転は、Luma 製 `Std::Terminal`(#96)が ANSI 列を作り、`host_write(1, ...)` で書く | Host の呼出しが増えない。偽Hostは、書かれたバイト列を記録するだけで、仮想スクリーンはテスト側に置ける(#97)。`io/console` の `IO#cursor=`・`#erase_line` などを使わないので、Ruby の版に依存しない。端末種別の差は xterm 系だけに限る(#96) |
| 専用呼出し | `host_term_move(row, col)` など | 呼出しが増え、偽Host・Verifier・GC のルートの契約が増える。ANSI 列の生成という「ロジック」が Host に入る(CLAUDE.md 1節・8節に反する) |

## 候補の比較(推奨の候補Aについて、観点ごと)
| 観点 | 候補A |
|---|---|
| Ruby 標準 API への対応 | `host_term_raw` → `IO#raw!` / `IO#cooked!`、`host_term_size` → `IO#winsize`(`[0,0]` は不明)、`host_poll` → `IO#wait_readable(秒)`。いずれも、`io/console`(Ruby 公式の標準拡張。`io/console.so`)と `IO` の標準メソッドだけで書ける。FFI・C拡張・gem は使わない |
| `--disable-gems` | 上の表の通り、3.2.3・4.1.0 の両方で読める。`require "io/console"` は、Host の実装(`lib/luma/host/terminal.rb`)の中だけ。**他の `lib/` は読み込まない**。`docs/dependencies.md` に `io/console`(用途: raw・端末サイズ。確認版 3.2.3・4.1.0。直接依存: `lib/luma/host/terminal.rb`)を足す案。ただし、CLAUDE.md 3節は、default/bundled gem という配布形態だけで認定しないことを求める。`io/console` は、Ruby 3.2.3・4.1.0 とも、拡張ライブラリとして配布内容にあることを、この環境で確認した(上の表)。公式の標準ライブラリ情報(配布の区分)の確認は、実装 Issue で行う(**未確認**) |
| テスト容易性 | `Host::Terminal.new(io:)` に、`raw!`・`cooked!`・`winsize`・`tty?`・`wait_readable`・`readpartial`・`write` を持つ偽 IO(`Struct` や小さいクラス)を注入する。ADR 0066 の `Host::Fds` と同じ流儀。偽IOが記録するのは、(1)状態遷移(cooked → raw → cooked)、(2)キー入力の列、(3)端末サイズ、(4)書かれたバイト列。擬似端末は使わない。CI は TTY が無くても通る |
| 非 TTY の動作 | 下記 |
| 異常終了時の復帰 | 下記 |
| UTF-8 のキー入力 | 下記 |
| キャンセル | 下記 |

## 非 TTY(パイプ・CI)のときの動作と診断 code
- `host_term_raw(fd, 1)`・`host_term_size(fd)` は、fd が TTY でないとき(`tty?` が偽、または `Errno::ENOTTY`)、**負の `Int` を返す。種別は `InvalidInput`(3)**、メッセージは `not a terminal`(`host_take_error_message()`)。trap にしない(失敗は値。ADR 0065・0066、CLAUDE.md 6節)。`Errno::ENOTTY` を新しい種別にしない(`IoKind` は8変種で足りる。ADR 0056)。
- `host_term_raw(fd, 0)`(戻す)は、TTY でなくても `0`(成功)。後始末の呼出しが、失敗しない。
- `host_poll` は、非 TTY(パイプ・ファイル)でも使える(`wait_readable` が動く)。
- **診断 code は、新設しない**(推奨)。Luma 側のラッパが `Err(IoError{kind: InvalidInput, ...})` を返し、`main` が `Err` を返せば、既存の規則で `error: not a terminal`・終了コード1(ADR 0025)。実行時の診断 code(LUMA-R・LUMA-H など)は、trap と未対応の構文のためで、I/O の失敗は値(`docs/diagnostics.md`、ADR 0066 の「新しい診断codeは無い」と同じ)。代わりの案(未決1): エディタの入口が、`Err` を `LUMA-C002`(CLI 入力の誤り)で `stderr` に出し、終了コード2にする。決めるなら、`host_exit(2)`(ADR 0073)と合わせる。
- 偽IOの `tty?` を偽にしたテストで、種別と `not a terminal` と、**Host の状態が変わっていないこと**を検査する。

## 終了処理: 端末を必ず元に戻す規則
1. **基本は `defer`**(CLAUDE.md 7節の明示的 close/defer): Luma のラッパは `host_term_raw(0, 1)` が成功した直後に `defer do host_term_raw(0, 0) end` を登録する(正常・`Err` 伝播・trap の経路で走る。ADR 0020・0101、設計書3.6)。`on=1` が失敗したら、`defer` を登録しない。
2. **Host の最後の安全網**: `Host::Terminal` が、`on=1` の呼出しで保存した状態を持ち、プログラムの終了(`luma run`/`exec` の終了処理。`Host::Resources` の閉じ忘れ検査と同じ場所、ADR 0020・0066)で、raw のままなら戻す。戻した場合、`stderr` に警告 `warning: terminal restored by host (raw mode was not closed)` を出す案。閉じ忘れの検査と同様に、偽Hostのテストで検出する(未決2: 警告にするか、診断 code(例: W 区分)にするか)。
3. **`host_exit`(ADR 0073)**: `defer` を走らせずに終了する。したがって、raw 中に `host_exit` を呼ぶ前に、呼出し側が戻す。**Host の終了処理(上の2)は、`host_exit` の経路でも走らせる**(推奨)。`host_exit` の規則(`defer` を走らせない)は変えない。
4. **シグナル**: raw モードでは、`ISIG` が切れて Ctrl+C がシグナルにならず、キー `0x03` として届く(`IO#raw` の既定。この環境で `intr: true` を指定しない場合の動作は、`io/console` の文書によるもので、**この ADR では実測していない**)。初版は、`SIGINT` を、端末からは出さない(Ctrl+C は `0x03` で、エディタが処理する)。外から送られた `SIGTERM`・`SIGHUP`・`SIGINT` は、Ruby の既定の動作で終了する(`Interrupt`・`SignalException`)。**`luma` の CLI は、`Host::Terminal` が raw 中のときに限り、`ensure` で戻す**(Ruby の `ensure` は、`Interrupt`・`SignalException`・`exit` でも走る)。`trap` を、利用者(Luma)へ公開しない(CLAUDE.md 8節)。
5. **戻せない場合**: `SIGKILL`・OOM・電源断では、端末は raw のまま残る。OS は戻さない。教材に、`stty sane`・`reset` を書く。確実な対策は無い(未決・制約)。`SIGTSTP`(Ctrl+Z)は、raw 中は `0x1A` として届き、シグナルにならない(同上、未実測)。
6. 検査(#97 の受け入れ条件と同じ): 偽IOで、「`on=1` と `on=0` が必ず対」を、正常終了・`Err`・trap・`host_exit`・Host の例外の経路で確かめる。

## UTF-8 の扱い
- **キー入力は `Bytes`(推奨)**。`host_read(0, max)` → `host_take_bytes()` のまま、新しい型を足さない。理由: 部分 read が UTF-8 の途中(多バイト文字の先頭バイトだけ)で切れうる。`String` で返すと、Host が不正な途中を扱う責任を持つ。`Std::Terminal` の解析(#96。文字・ESC 列・不明・**不完全な UTF-8 と不正な UTF-8 の区別**)を Luma で行う。標準ライブラリのロジックは Luma(CLAUDE.md 8節)。
- 画面出力は `Bytes`(`host_write(fd, Bytes)`)。`String` → `Bytes` は `Std::Bytes` の既存の変換。
- **端末の列幅(全角・結合文字)は、初版の範囲外**(#89)。カーソルの桁は、Unicode スカラー値の個数と見なし、全角が来たら、表示がずれることを制約として教材に書く。
- raw モードの `max` は、既存の上限(ADR 0066: 1 MiB)のまま。エディタは 16〜64 程度で読む。

## 並行実行(M10)との関係と、入力待ちのキャンセル
- 初版は、**M10 の `Task`・`Context` を前提にしない**。`host_read(0, ...)` は、入力が来るまでブロックする(協調的な実行では、プログラム全体が止まる)。
- キャンセル可能な待ちの基礎として、`host_poll(fd, timeout_ms)` を、初版から入れる(推奨)。エディタは、`host_poll` で「入力あり」を確かめてから `host_read` する。これで、(1)単独の ESC の判別、(2)タイマ・再描画の足場、を得る。`Context` のキャンセルとの結び付け(待機の解除、`scope` 終了時に入力待ちを止める)は、**M10 の後に回す**(CLAUDE.md 7節のキャンセル規則は、M10 で決める)。`host_poll` の `timeout_ms` を短く保つ(例 50〜100)ことで、M10 の後に、キャンセルの確認点にできる(未検証の設計判断)。
- 保留中の値(`host_take_*`)のタスク間共有は、`self_hosting.md` 10節の未決のまま(M10 の前に再確認)。端末の fd 0・1・2 は、**1つのタスクが所有する**前提(複数タスクが raw を呼ばない)。M10 の後に、この規則を確認する。
- `SIGWINCH`(端末サイズの変更)は、初版では扱わない。エディタが、描画のたびに `host_term_size` を呼ぶ(ポーリング)。

## GC・Verifier・形式への影響(実装 Issue の見積り)
- 新しい命令は3つ(`TERM_RAW`・`TERM_SIZE`・`POLL`)。ADR 0066 の `FD_*` と同じ形の互換追加(`.lbc` の `format_version` は 1 のまま)。Verifier の効果検査・型検査・参照評価器と VM の一致(固定 seed、`--gc-stress`)を、ADR 0066 に準じる。MIR 経路は対象外(H001)。
- 戻り値は `Int` だけで、ヒープに載る一時値は無い。保留中のエラーメッセージ(`not a terminal`)は、既存の `host_take_error_message()`(GC のルートの規則は ADR 0066)。
- 名前は暫定(`host_term_*`・`host_poll`)。

## 推奨 = 決定(2026-12-29 承認。候補A。1〜6は暫定判断として、覆せる)
1. **候補A**(`host_term_raw`・`host_term_size`・`host_poll` の3呼出し)。
2. 画面出力は、既存の `host_write` + Luma 製 ANSI 列(#96)。専用の画面呼出しは足さない。
3. 非 TTY は、`InvalidInput`(`not a terminal`)の値。新しい診断 code は無し。
4. 復帰は、`defer`(基本)+ Host の終了処理(安全網。`host_exit` の経路を含む)。
5. キー入力は `Bytes`。全角幅は初版の範囲外。
6. キャンセルは M10 の後に回す。初版は `host_poll` を足場にする。

## 未決(ユーザーの決定が要る)
1. 非 TTY の診断: 値(`Err`)だけにするか、エディタの入口で `LUMA-C002` を新設するか。
2. Host の安全網で戻したときの扱い: 警告だけか、診断 code(W 区分)を付けるか。
3. `host_term_size` の「2値を1つの `Int` に詰める」形でよいか(代わりに `host_term_rows`・`host_term_cols` の2呼出し)。
4. `host_poll` を初版に入れるか、単独 ESC の判別を後回しにして、入力待ちの非ブロックを M10 の後にするか(入れない場合、ESC キーが使えない、または ESC 列の解析に、次の入力まで待つ制約が付く)。
5. 標準入力が端末でないときに、`/dev/tty`(候補D)を使うか。
6. `io/console` の、公式の標準ライブラリ情報(配布区分)の確認。実装 Issue で行い、`docs/dependencies.md` に記録する。
7. 実端末での挙動、`SIGWINCH`・`SIGTSTP`・`SIGHUP` は、**未検証**。
8. 他の OS(macOS・Windows)での挙動。Windows は範囲外(#89)。

## 決定後に起票する実装 Issue(案。まだ起票しない)
1. `host_term_raw`・`host_term_size`・`host_poll` の実装(命令、Verifier、型検査、偽IO、`lib/luma/host/terminal.rb`、`docs/dependencies.md`、`self_hosting.md` 6節の更新)。
2. `Std::Terminal` のラッパ(Luma、#96)と、`defer` による復帰の教材。
3. 偽端末の結合試験基盤(#97)。
4. 例題(#98)。#91(可変状態の方針)の決定に依存する。

## 影響
- この ADR 単独では、コード・仕様・依存を変えない。`docs/dependencies.md` への追記項目: `io/console`(案、上記)。
- #91(可変状態)・#96・#97・#98 と整合: #96 は Host の呼出しを増やさず #89 の API に載る(本案は `host_write`/`host_read` を再利用)。#97 は raw の対の検査と非 TTY の検査を要求する(本案の偽IOで可能)。#98 は「端末は必ず復帰する」を要求する(`defer` + Host の安全網)。#91 は未決で、この案は、状態を不変の作り直しまたは Array/Map で持つ前提に立つ(ADR 0079)。
