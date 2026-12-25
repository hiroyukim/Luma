# ADR 0063: Std::Bytes と Std::Text の実装(Issue #54、ADR 0057 決定2・3の実装)

日付: 2026-12-25 / 状態: 承認済み(2026-12-25、luma-cycleが自動承認。ユーザー委任。ADR 0057 の案Aを実装する範囲の設計判断)。後から覆せる。

## 決定(ADR 0057 の通り。新しい組込み・構文・診断codeは足さない)
`stdlib/bytes.lm`(`module Std::Bytes`)と `stdlib/text.lm`(`module Std::Text`)を Luma で書く。使う組込みは既存の `to_bytes`・`byte_length` と、ADR 0062 の `bytes_get`・`bytes_slice`・`bytes_concat`・`bytes_from_array` だけ(`string_from_utf8` は使わない。復号は Luma で書く)。`require "std/bytes"`・`require "std/text"` で読み込む(ADR 0024)。

## 暫定判断(この ADR で決めたこと。名前・失敗の形は後から変えられる)
1. **`Std::Bytes`**: `get(b, pos): Int`、`slice(b, start, len): Bytes`(開始位置と長さ)、`concat(a, b)`、`from_array(xs)`、`length(b)` は組込みの薄い包み(trap は R006・R007 がそのまま伝わる)。`equals(a, b): Bool`、`starts_with(b, prefix): Bool`、`index_of(b, needle): Option[Int]` はループで書く。空の `needle`/`prefix` は一致(`index_of` は `Some(0)`)。補助 `match_at(b, pos, needle)` も公開される(モジュール内の可視性制御が無いため。使用は想定しない)。
2. **`Std::Text.decode_scalar(b, pos): Option[DecodedScalar]`**: `DecodedScalar{value, width}`(幅はバイト数)。**拒否は trap でなく `None`**(不正な列は外部入力の失敗。ADR 0057 の方針)。`pos` が範囲外(負、長さ以上)も `None`(trap にしない。走査ループが終端で呼べるようにするため)。拒否する列は ADR 0062 の `string_from_utf8` と同じ(過長、サロゲート、U+10FFFF 超、途中で切れた列、孤立した継続バイト)。
3. **`Std::Text.line_column(b, offset): Option[LineColumn]`**: `LineColumn{line, column}`、1始まり、列はスカラー値単位。LF で行が増える(CRLF の CR は前の行に属し、列に数える。C0 の `SourceFile#location` と同じ)。`offset` は 0 以上、長さ以下(半開区間の終端を含む)。**`None` になる場合**: 範囲外、`offset` がスカラー値の途中、`offset` より前に不正な UTF-8 がある。C0 は途中の位置を `scrub` で数える(定義は偶然)ので、Luma 側は「定義しない」とした。`offset` より後ろは読まない。
4. **`Std::Text.parse_int(text: String): Option[Int]`**: 先頭の `-` は1つまで、続いて ASCII の数字が1個以上だけ。空文字・`-` だけ・空白・`+`・`_`・全角数字・余りは `None`。`Int` は任意精度なので桁あふれしない。`-0` は `0`。引数を `String` にしたのは、ADR 0057 が「桁を `Int` で畳み込む」と書くだけで入力型を決めていないため(`Bytes` 版は足さない。必要なら `string_from_utf8` で往復できる)。
5. **構造体 `DecodedScalar`・`LineColumn` はトップレベル**(構造体名はプログラム全体で1つの名前空間。モジュールに入れられない)。利用者が同名を定義するとT005になる。
6. **`!`(否定)が無い**ため、`equals` などは `&&`・変数のフラグで書いた。`?` で終わる名前も字句として使えない(`starts_with?` ではなく `starts_with`)。

## 差分テスト
位置変換は、固定seed(54)のランダムなマルチバイト入力(LF・CRLF・2〜4バイトの文字)で、全バイト位置について `Luma::SourceFile#location`(C0)と一致する(文字の途中は `none`)。復号は固定seedのランダムなバイト列で Ruby の `valid_encoding?` と一致する。いずれも参照評価器とVMの両方。

## 範囲外・制約
- MIR対応(`luma ir`・`--via mir`)は H001 のまま。`Std::IO` の Reader/Writer、`String` の比較・整列・部分列、バイト列リテラルは足さない。
- Ruby製VMで O(n) の走査を O(n) 回行うので、大きな入力には遅い。`line_column` は呼出しごとに先頭から数える(索引を持たない)。
- `luma` の `--gc-stress` での検査は、組込み側(ADR 0062)のものに任せ、この Issue では追加していない。
