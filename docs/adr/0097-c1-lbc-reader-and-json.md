# ADR 0097: C1 の `.lbc` 読込み(JSON の読込みと形の検査)(Issue #81、暫定)

日付: 2026-12-27 / 状態: 承認済み(2026-12-27、luma-cycleが自動承認。ユーザー委任)。根拠: ADR 0015(`.lbc`)・0068(決定的な出力)・0075(JSON 整形器)・0091(json gem の版に依存しない)・0096、`lib/luma/bytecode/serializer/decoder.rb`・`fields.rb`・`tables.rb`、CLAUDE.md 第1節(言語本体は外部ライブラリを使わず、Ruby Marshal を使わない)。仕様(`docs/spec/`)は書き換えない。

## 決定
1. **C1 に最小の JSON 読込み(`jread.lm`)を自前で書く**。C0 の `Serializer::Decoder` は標準ライブラリの `JSON.parse` を使うが、C1 には Ruby の json が無い(`Std::JSON` は範囲外)。`.lbc` を読んで検証するには、読込みが要る。文法は RFC 8259。最大の入れ子16(C0 の `MAX_NESTING`)で、17段目を拒否する。整数は任意精度。**浮動小数点数は `JvFloat`(元の文字列)として整数と区別する**(C0 の `Float` が `Integer` でないため B004 になる挙動を保つ)。書出し用の `Json`(`json.lm`)とは別の型 `Jv`(読込み)にした(書出しの型に `JFloat` を足すと、書出しの網羅的な `case` を全部直すため)。
2. **形の検査と文言は C0 の `Decoder`・`Fields` と同じ**(B002・B003・B004。`decode_instruction`・`decode_constant`・`decode_span`・`decode_function` の順序と、`instruction 0 operand must be …` 等の文言)。型名・opcode 名の形(`TYPE_NAME_FORMAT`・`OPCODE_FORMAT`)も同じ。
3. **B001(JSON として読めない)の文言は C1 独自**。C0 は `JSON::ParserError` のメッセージの先頭行 80 文字を入れるが、これは json gem の版で違う(`--disable-gems` の 2.6.3 は `unexpected token at '…'`、`bundle exec` の 3.3.2 は別の文言)。C1 は `bytecode is not valid JSON: ` までを合わせ、後ろは C1 の理由(`unexpected token at byte N`・`nesting of 17 is too deep`・`unexpected end of input`)。code・stdout・終了コード・接頭辞が C0 と一致することを検査する。`invalid UTF-8` だけは文言も一致(C0 が自前で出す)。
4. **C0 と違う JSON の扱い(制約。status.md に記録)**: (a) Ruby の json が読み飛ばす `/* */`・`//` のコメントは、C1 は B001 にする。(b) 対のないサロゲート(`\ud800`)は B001。(c) 入れ子の限界は、json 2.6.3 と同じ(17段で拒否)。json 3.3.2 は、最も内側が空の配列のとき17段を受理する(版による C0 自身の差。差分テストの入力は、最も内側に値を置いて避けた)。(d) キーの重複は最後が勝つ(Ruby の Hash と同じ)。
5. **範囲外の表と文字列の定数は、読込みを続けて「未対応の理由」に溜める**(ADR 0096 決定2)。構造体表・配列型表・Map型表・列挙型表・ブロック型表の**要素**の形(B004)は検査しない(C0 は B004 を出しうる。空でない表は範囲外として未対応にする)。`structs` は必須、他の4表はキーが無ければ空(C0 の互換と同じ)。
6. **診断に埋める値の `inspect`**: `rbinspect.lm`。文字列は `inspect.lm`(ADR 0077 の制約=未割当て符号位置の表を持たない、を引き継ぐ)。ハッシュは Ruby 3.2 の `{"a"=>1}`(3.4 以降は `{"a" => 1}`)。JSON の浮動小数点数は、書かれた文字列をそのまま出す(Ruby の `Float#inspect` と違いうる。型名の位置に浮動小数点数が書かれた不正な .lbc の B004 のメッセージだけ)。
7. **埋め込みソース**(`source`)は、`path` と `text` の2つの文字列。`.lbc` に入る本文は JSON の文字列(有効な UTF-8)なので、C0 の `source text is not valid UTF-8` は C1 では起きない(対のないサロゲートは決定4で B001)。

## 未決・制約
- JSON のコメント・浮動小数点数の `inspect`・B001 の後ろの文言は C0 と一致しない(上記)。
- 汎用の JSON 読込み(`Std::JSON`)は M12 の仕事。この `jread.lm` は `.lbc` の読込みだけに使う。
