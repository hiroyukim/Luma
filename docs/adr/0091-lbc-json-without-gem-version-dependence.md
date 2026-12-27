# ADR 0091: `.lbc` の JSON 書出しを、json gem の版に依存させない(Issue #75、暫定)

日付: 2026-12-27 / 状態: 承認済み(2026-12-27、luma-cycleが自動承認。ユーザー委任)。根拠: `docs/spec/self_hosting.md` 3節(5. ホストが変わっても同じバイト列)、ADR 0068(決定的な出力)、ADR 0078 決定1(`ast --json` の空の配列・オブジェクトの書式)、Issue #75(C1 の `.lbc` を C0 とバイト一致させる)。仕様(`docs/spec/`)は書き換えない。

## 背景(確認した事実)
- C0 の `Bytecode::Serializer.dump` は `JSON.pretty_generate` を使っていた。空の配列の書式が json gem の版で違う: `--disable-gems`(Ruby 3.2.3 に同梱の json 2.6.3)は `"structs": [\n\n  ]`、`bundle exec`(json 3.3.2)は `"structs": []`。同じ入力から、実行の仕方で別のバイト列になり、spec 3節の5(ホストが変わっても同じバイト列)を満たさない。`ast --json`・`tokens --json` は ADR 0078 で自前整形 `Luma::JsonWriter` に替え済み(空は `[]`・`{}`)。
- C1 の `build`(Luma)は、`compiler/json.lm` の `Luma::Json.pretty`(ADR 0075・0078。空は `[]`・`{}`)で書く。

## 決定
- C0 の `Serializer.dump` を `Luma::JsonWriter.pretty` に替える。整形(2空白の字下げ、`"key": value`、キーの順序、文字列のエスケープ)は `JSON.pretty_generate` と同じで、**空の配列・オブジェクトだけ `[]`・`{}`**(json 3.3.2 の出力と同じ)。末尾の改行1つは従来どおり。
- `.lbc` の読込み(`Serializer.decode`)は、これまでどおり標準ライブラリの `JSON.parse`。**形式の版 `format_version` は 1 のまま**(読み手には空白の違いしかない。`[\n\n]` も `[]` も読める)。
- 影響: `--disable-gems` で作った `.lbc` の、空の表(`structs`・`array_types`・`enums`・`block_types`、引数なしの関数の `params`)の書式が変わる。`bundle exec` で作ったものは変わらない。コミットされた `.lbc` は無い(`bootstrap/README.md`)。

## 検査
- `test_c0_lbc_empty_tables_are_the_same_under_both_json_versions`(`RUBYOPT` を外した `--disable-gems` の子プロセスと、現在の環境で、同じバイト列・`[\n\n` を含まない)。C0 と C1 のバイト一致(`sh3_core_diff_test`)の前提。

## 未決・制約
- 他に `JSON.pretty_generate` を使う箇所(`lib/luma/` 内)は無い(`.lbc` の書出しが最後の1か所だった)。`JSON.parse`(読込み)は json gem の版の違いで挙動が変わらない範囲だけを使う。
