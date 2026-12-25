# ADR 0070: read_line と Std::FS.read_text の置換(Issue #61 の単位2、SH1、暫定)

日付: 2026-12-25 / 状態: 承認済み(2026-12-25、luma-cycleが自動承認。ユーザー委任。テスト3084件・RuboCop指摘なし、性能: 固定ワークロード比0.96、examples比1.00)。実装 Issue #61 の設計判断。ADR 0065 決定3、ADR 0069 の続き。`docs/spec/self_hosting.md`(v0.2)の10節の未決事項(フィールド書込み、型パラメータ制約、既定メソッド、保留中の値のタスク間共有)は確定していない。

## 範囲
- 実装した: (a) `Std::File.read_line`(`File` 専用)、(b) `Std::FS.read_text` を `Std::File.open`・`read_all`・`close_quietly` と `string_from_utf8` の組合せで置換(札方式を使わない)。
- 今回やらない(Issue #61 に残す): `Std::IO.puts` の fd 1 への置換、札方式(`host_read_text`・`host_take_text`・`host_error_message`)・`host_write_line`・`Host::Console`・`Host::TextFiles` の廃止(`read_text` が使わなくなったので、札の経路は呼び手がいない。廃止は次の単位)、ADR 0025 の上書き。これらは変更していない。

## 暫定判断(後から覆せる。報告で目立たせる)
1. **`read_line` の契約(ADR 0056 に定めが無かったので、ここで暫定的に決めた)。** 戻り値は `Result[Option[String], IoError]`。
   - 行の区切りは LF。LF で終わる行は LF を除き、直前が CR ならその CR も除く(CRLF が1つの改行。`examples/lines`・設計書9節と同じ)。単独の CR は改行ではなく、行に残る。
   - LF が無いまま EOF なら、残りを最後の行として返す(`"a"` は `Some("a")` の後に `None`)。末尾が LF のとき、その後に空の行は作らない(`"a\n"` は `Some("a")`、`None`)。バイトが無いまま EOF なら `Ok(None)`、EOF の後も `None`。空の行は `Some("")` で EOF と区別する。
   - 行はUTF-8として復号し、不正なら `Err(InvalidData)`(その行は消費済みで、次の `read_line` は次の行を返す)。読みの失敗・`Closed` は、それまでの部分行を捨てて `Err`。
2. **`read_line` は1バイトずつ `read(1)` する(バッファしない)。** 行の後ろのバイトを先読みして失われることがなく、`File` の構造体(`fd`・`state`)を変えずに済む。代償は Host 呼出し回数が多いこと。バッファ付きの行読み(`BufReader[R]`)は #36 の後(Issue #61 の範囲外)。性能は未計測。
3. **`read_text` の失敗の `kind` は、従来どおり `Io(Other)`。不正なUTF-8だけ `Io(InvalidData)`(Issue の指示)。** Host の種別コード(`NotFound` など)から `Io(NotFound)` へ細分化すると、既存テスト(`io_error_convert_m7_test` の `Io(Other)`)の検査内容が変わるため、今回は行わない(細分化は別の判断)。メッセージは従来と同じ形 `cannot read PATH: 理由`(`examples/lines` の stderr、`stdlib_cli_test` を維持)。開けない失敗は Host の `cannot open PATH: 理由`、読みの失敗は `cannot read fd N: 理由` から理由を取り出して組み直す(`Std::FS.reason_after`)。理由が取り出せない形なら、Host のメッセージ全体を理由にする。
4. **`read_text` は読み終えたら(成功・失敗・不正なUTF-8のどれでも)ファイルを閉じる。** `close` の失敗は捨てる(`close_quietly`)。
5. **`require "std/fs"` は `std/file` を読み込むので、`File`・`BufWriter`・`Progress` が予約名になる**(ADR 0069 判断5。以前は `std/fs` だけなら使えた名前)。
6. **テスト補助の移行。** `StdlibPrograms.run_both_with_host` は、`read_text` が fd 経由になったので、`Host::Fds` を偽のファイル系(`StdlibFdFS`、読み専用)つきで渡す。検査内容(出力・メッセージ・kind)は変えていない。`ir_module_cli_m8_test` の MIR経路の H001 は、`examples/lines` では先に `puts`(`stdlib/io.lm` の `host_write_line`)で見つかるので、その位置に更新した(MIR未対応であること自体は同じ)。

## 検証方針(テスト)
`test/unit/read_line_text_test.rb`: 偽I/Oで、LF・CRLF・単独CR・行末無し・空ファイル・マルチバイト(部分readの境界をまたぐ)・不正なUTF-8・読みの失敗・Closed・閉じ忘れ。参照評価器・VM・`--gc-stress` のVMの一致と、固定seed(61)の乱数文章の差分テスト。`test/integration/read_line_text_cli_test.rb`: `--disable-gems` の別プロセスで実ファイル。

## 影響
- 変更: `stdlib/file.lm`(`read_line`)、`stdlib/fs.lm`(`read_text`)。新しい組込み・構文・診断codeは無い。
- 追加: テスト、ADR、教材の更新(`docs/lessons/sh1-file.md`)、README。
