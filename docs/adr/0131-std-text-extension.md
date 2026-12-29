# ADR 0131: Std::Text の拡張(スカラー値単位の操作・split/join・ASCII 文字種判定)(Issue #93、暫定判断)

日付: 2026-12-30 / 状態: **暫定**(ユーザー承認待ち。`luma-cycle` による自動承認の対象外。下の「ユーザーの確認が要る点」を、ユーザーが確認してから承認する)。`docs/spec/` は編集しない。根拠: ADR 0057 決定2・3、ADR 0063(`decode_scalar`・`line_column`・`parse_int`)、ADR 0128(範囲外は `None` の流儀)、CLAUDE.md 6節(Span はバイト位置、表示はスカラー値単位)、Issue #93。

## 決めたこと(暫定。後から覆せる)
1. **新しい関数は `String` を受ける**(`scalar_count`・`byte_offset_of`・`substring`・`char_at`・`scalar_at`・`split`・`join`)。既存の `decode_scalar`・`line_column` は `Bytes` のまま。`String` は常に正しい UTF-8 なので、`String` 版は不正な列を扱わない。位置・長さはすべて**スカラー値の数**で、バイト位置は `byte_offset_of` だけが返す(両者を混同しない API)。組込み・Host・命令は増やさない(`to_bytes`・`bytes_slice`・`string_from_utf8` と `decode_scalar` だけで書く)。
2. **範囲外は trap にせず `None`**(ADR 0128 と同じ流儀)。`byte_offset_of(s, i)` は `0 <= i <= scalar_count`(`i == scalar_count` は全体のバイト長。半開区間の終端を表せる)。`substring(s, start, len)` は `0 <= start`・`0 <= len`・`start + len <= scalar_count`(長さ0は有効。`Std::Bytes.slice`・`Std::Array.slice` と同じ範囲)。
3. **`char_at(s, i)` は1スカラー値の `Option[String]`、`scalar_at(s, i)` は値の `Option[Int]`**(`0 <= i < scalar_count`)。Issue は `char_at` だけだが、文字種判定がスカラー値の `Int` を取るので、値を返す `scalar_at` を足した(判定の入力を作るのに必要)。`Char` 型は無い。
4. **`split(s, sep)`**: 重ならない最左一致で区切る。連続・先頭・末尾の `sep` は空文字列の要素になる(`split(",a,,b,", ",")` は `["", "a", "", "b", ""]`)。空の `s` は `[""]`(`sep` が空でないとき。Go の `strings.Split` と同じ)。**空の `sep` は1スカラー値ごと**に分け、空の `s` なら `[]`(Go と同じ)。照合はバイト列で行う。正しい UTF-8 同士なので、一致は常にスカラー値の境界に揃う。`join(parts, sep)` は空配列で `""`。`join(split(s, sep), sep) == s` が成り立つ(`sep` が空でないとき)。
5. **文字種判定は ASCII だけ**(`is_space`・`is_digit`・`is_alpha`・`is_alnum`・`is_word`。引数はスカラー値の `Int`)。空白は SP・HT・LF・VT・FF・CR(9〜13 と 32)。`is_word` は ASCII の英数字と `_`(Vim の `w` の既定に近い。`b`・`e` も同じ分類を使える)。**Unicode の厳密な分類は範囲外**で、U+00A0・全角空白・非 ASCII の文字や数字はすべて `false`。結合文字・全角幅も範囲外(Issue #93 の範囲外と同じ)。
6. **不正な UTF-8 は `Bytes` 版で `None`**: `scalar_count_bytes(b): Option[Int]` と `byte_offset_of_bytes(b, i): Option[Int]`。不正な列(孤立した継続バイト、途中で切れた列、過長、サロゲート、U+10FFFF 超)に達したら `None`。`byte_offset_of_bytes` は、`i` までに不正な列が無ければ、それより後ろの不正を見ない(`line_column` と同じ)。`String` 版の `scalar_count` は不正が起こらないので `Int` を返す。
7. **`line_column` との整合**: `byte_offset_of(s, i)` が返すバイト位置を `line_column` に渡した列は、C0 の `SourceFile#location` の列と一致する(固定seedの差分テストで検査)。
8. **`substring`・`byte_offset_of` は O(n)**(先頭から数える。索引を持たない)。ループで繰り返すと O(n^2)。エディタが行ごとに `String` を持つなら実用上は足りるが、大きい行では `Bytes` と位置を持ち回る方がよい。

## ユーザーの確認が要る点(自動承認の対象外)
- **新関数が `String` を取り、既存関数が `Bytes` を取る**(決定1): 不統一に見える。`Bytes` 版を足して統一する案もある(今は不正な列が起こりうる2関数だけ `Bytes` 版を足した)。
- **範囲外を `None` にする**(決定2): trap にする案もある。
- **空の `sep` をスカラー値ごとに分ける**(決定4): エラー(`None`)にする案もある。戻り値が `Option` でないので、今は Go に倣った。
- **`scalar_at` の追加**(決定3): Issue にない関数。
- **`is_word` に `_` を含める**(決定5): 英数字だけにする案、`-` を含める案もある。非 ASCII を `false` にするので、日本語の語は単語として動かない(`w` の移動は1文字ずつ止まる)。

## 未検証・制約
- MIR(`luma ir`・`--via mir`)は、`Bytes` 型を使うため **LUMA-H001** のまま(`std/io` の時点で止まる。ADR 0059)。参照評価器とVMだけで検査した。
- `--gc-stress` のVMでは検査していない(`split` が作る配列と文字列は、ADR 0128 と同じ作りだが、この Issue では計測していない)。
- 結合文字・全角幅・正規化・大文字小文字の変換・Unicode の単語境界は未対応。
- 計測した性能は無い。
