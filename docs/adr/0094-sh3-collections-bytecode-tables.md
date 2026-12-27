# ADR 0094: C1 の型の表・列挙型表・文字列定数・`.lbc` の書式(C0 とバイト一致させる規則)(Issue #76、暫定)

日付: 2026-12-27 / 状態: 承認済み(2026-12-27、luma-cycleが自動承認。ユーザー委任)。根拠: ADR 0017(配列型表)・0059(`pop`)・0061(Map型表)・0062(`string_from_utf8`)・0068(決定的な出力)・0091(`.lbc` の整形)・0093、`lib/luma/compiler.rb`・`compiler/{arrays,maps,text}.rb`・`bytecode/serializer/encoder.rb`、Issue #76。

## 決定(C0 の観察できる挙動を写す。C0 の仕様の追加ではない)
1. **配列型表・Map型表は、その型を使う命令を出した順**に作る(`NEW_ARRAY`・`NEW_MAP`。重複は1つ)。型検査の順ではない。関数は定義順に出し、入れ子のリテラルは内側が先(後置順)。引数の型にしか現れない型(`def f(xs: Array[String])` だけ)は載らない。C1 は `Luma::Bc.add_type`(C0 の `array_type_index`・`map_type_index`)。
2. **列挙型表(単相化した `Option[T]`)は、型検査が作った順**(C0 の `@enums` の挿入順)。`ARRAY_POP`・`MAP_GET`・`STR_FROM_BYTES` のオペランドは、結果の型 `Option[T]` の、この表の添字(`Luma::Bc.type_index`)。各項目は `{name: "Option[T]", variants: [{name: "Some", fields: ["T"]}, {name: "None", fields: []}]}`。
3. **`.lbc` のキーの順序**: `format`・`format_version`・`top_locals`・`constants`・`structs`・`array_types`・`enums`・`block_types`・(`map_types`: Map を使うときだけ)・`functions`・`instructions`・`source`。Map型表は `block_types` の後(C0 の `type_tables.merge(map_type_table)`)。Map を使わない `.lbc` に `map_types` を書かない(ADR 0061)。
4. **文字列定数**は `{"type": "string", "value": "..."}`。定数表では、同じ種類で内容が等しい文字列を1つにまとめる(Int の `1` と String の `"1"` は別。`Luma::Bc.same_const`)。文字列の JSON の引用は、#75 の `Luma::Json.quote`(制御文字・`"`・`\` を `\u00XX`/`\n` などにし、それ以外はそのまま)で、C0 の `JsonWriter` とバイト一致する(U+2028・U+0085・U+007F・U+00A0・U+10FFFF の入力で確かめた)。
5. **補間**: 部分を左から右に積み、型が `String` でない部分(`Never` を含む)に `TO_S`(Span は部分のもの)、最後に `CONCAT n`(Span は補間全体)。`#{}` の中は1行(Lexer の制約。C0 も同じ)。
6. **関数表の引数・戻り型の名前**は、型検査が集めた署名(`TProgram.syms`)の `Ty.name`。`Array[Int]`・`Map[String,Int]` の書式は C0 の型の記号と同じ。
7. **メソッドの命令**: 配列 `push`→`ARRAY_PUSH`、`set`→`ARRAY_SET`、`len`→`ARRAY_LEN`、`pop`→`ARRAY_POP idx`。Map `set`→`MAP_SET`、`get`→`MAP_GET idx`、`has`→`MAP_HAS`、`remove`→`MAP_REMOVE`、`len`→`MAP_LEN`、`keys`→`MAP_KEYS`。添字は `INDEX_GET`。対象・引数は左から右に積む。範囲外の添字・空の配列などの trap は VM の命令が行う(C1 は命令を出すだけ)。`pop` は空なら trap ではなく `None`(ADR 0059)。
8. **組込み関数の命令**(C0 の `Builtins::FUNCTIONS`): `bytesize`→`STR_BYTESIZE`、`scalar_count`→`STR_SCALARS`、`to_bytes`→`STR_TO_BYTES`、`byte_length`→`BYTES_SIZE`、`bytes_get`→`BYTES_GET`、`bytes_slice`→`BYTES_SLICE`、`bytes_concat`→`BYTES_CONCAT`、`bytes_from_array`→`BYTES_FROM_ARRAY`、`string_from_utf8`→`STR_FROM_BYTES idx`、`byte_array`→`BYTES_TO_ARRAY`。表は `symbols.lm` に写したので、**C0 の `Builtins::FUNCTIONS` が変わったら追従が要る**(ADR 0088 決定3 と同じ制約。変異・差分テストが検出する)。

## 未決・制約
- 文字列の JSON の引用で、`\b`・`\f` などの短い形(C0 は `\b`・`\f` を使う)は、Luma のソースから作れない(エスケープは `\n`・`\t`・`\r`・`\"`・`\\`・`\#` だけ)ので、この単位の入力では現れない。C0 のソースに対応が増えたら再確認する。
- `Std::Bytes`/`Std::Text` の関数(`stdlib/`)は、`module`・`require`(#78)と `case`/`Option`(#77)が要るので、この単位では C1 でコンパイルしない。
