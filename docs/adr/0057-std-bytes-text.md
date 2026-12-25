# ADR 0057: Std::Bytes と Std::Text の最小API(案Aを採用、暫定)

日付: 2026-12-25 / 状態: 承認済み(2026-12-25、ユーザーが案Aの採用と既定値のとおりの記録を指示。**暫定判断**として記録し、後から覆せる)。**決定のみ。実装は含まない。** 実装は別Issueとして起票する。

## 背景
ADR 0056(IoError・Reader・Writer)の `write_all` は、残りのバイトを切り出す操作を必要とする。セルフホスト仕様の草案(`docs/spec/self_hosting.md` 5節・10節の未決事項2)も、`Bytes` と `String` の操作を前提にしている。設計書3.4節は「`String` は不変UTF-8文字列。バイト列は `Bytes` と分ける」、9節は「Std::Text / Std::Bytes は言語主体」とする。

## 実装の現状(確認済み。2026-12-25、コミット 01bbdb2 時点)
- `Bytes` は不変のバイト列。組込みは `to_bytes(String)`、`byte_length(Bytes)`、`byte_array(Bytes): Array[Int]` の3つだけ(`lib/luma/builtins.rb`)。添字、部分列、連結、`Array[Int]` からの変換、`String` への変換は無い。
- **`==`/`!=` は `Bytes` に使えない**(`LUMA-T001`: operand of ==/!= must be Int)。`Bytes` の内容比較は、Lumaで書く必要がある。
- `Array` のメソッドは `push`・`set`・`each` と添字だけで、**長さを返すAPIが無い**。
- `Bytes` は MIR では H001(ADR 0030は `String` だけをヒープ参照型に入れた)。

## 検討した案
- **A(採用)**: 組込みを最小(5つ)だけ足し、それ以外は Luma で書く。
- B: `find`・`split`・`starts_with` などの豊富な組込みを Ruby に委譲する。セルフホストの趣旨(高水準を Ruby へ委譲しない、CLAUDE.md第8節)に反するため不採用。
- C: `Bytes` を `Array[Int]` に統一する。ADR 0056 の Reader の契約(`Bytes`)と `String` の区別が崩れるため不採用。

## 決定

### 1. 追加する組込み(5つ。stdlib の中での使用を想定。名前は暫定)
| 組込み | 型 | 規則 |
|---|---|---|
| `bytes_get` | `(Bytes, Int): Int` | 0〜255を返す。範囲外は trap(`Array` の範囲外と同じ規則) |
| `bytes_slice` | `(Bytes, Int, Int): Bytes` | 開始位置と長さ。`0 <= start`、`0 <= len`、`start + len <= 長さ` を外れると trap。新しい `Bytes`(コピー)を返す |
| `bytes_concat` | `(Bytes, Bytes): Bytes` | 新しい `Bytes` を返す |
| `bytes_from_array` | `(Array[Int]): Bytes` | 各要素が0〜255でないと trap |
| `string_from_utf8` | `(Bytes): Option[String]` | UTF-8として正しいときだけ `Some`。過長な符号(overlong)とサロゲートは拒否する。失敗は値(`None`)で、呼出し側が `IoError(kind: InvalidData)` に変える |

- 失敗の区別(設計書3.4節): プログラムの誤り(範囲外、バイトの範囲違反)は trap、予期できる外部入力の失敗(不正なUTF-8)は値。
- trap の診断codeは、既存の範囲外のcode(`Array` の範囲外)を流用するか、別codeにするかを、実装 Issue で決める(`docs/diagnostics.md` で重複しないこと)。
- 新しい命令を足す場合(VM・Verifier・`.lbc`)は、ADR 0015 の互換追加の規則に従い、実装 Issue のADRに理由を記録する。

### 2. Luma で書くモジュール
- **`Std::Bytes`**: 名前付きのAPI(`get`、`slice`、`concat`、`from_array`、`length`)。加えて、`equals`(`==` が使えないため)、`starts_with`、`index_of` などは、ループで書く(組込みにしない)。
- **`Std::Text`**: UTF-8の1文字の復号(`decode_scalar(bytes, pos)`: 値と幅を返す)、バイト位置から(行、Unicodeスカラー値単位の列)への変換(設計書: SpanはUTF-8のバイト位置の半開区間、表示は1始まりの行・Unicodeスカラー値単位の列)、`parse_int`(桁を `Int` で畳み込む。`Int` が任意精度なので組込みは不要)。

### 3. 方針
- `Bytes` は不変。`bytes_slice` と `bytes_concat` はコピーを返す。Ruby製VMでループ内の連結は O(n²) になるので、`Array[Int]` に貯めて `bytes_from_array` で一度に作る書き方を、教材で示す。
- バイト列のリテラルは追加しない(新しい構文を足さない)。`to_bytes("...")` と `bytes_from_array` を使う。
- `starts_with`・`index_of` などは組込みにしない(案Bの方向へ進めない)。性能が問題になった場合は、計測して別のADRで見直す。

## 依存と未決のまま残る点
- **`Array` の長さを返すAPIが先に必要。** `byte_array` した配列を走査する Luma コードに要る。この ADR には含めず、`Std::Collections` の決定(`Map`/`Set`/追加可能な `Array`)で扱う(案: `len` を `Array` のメソッドにする)。
- `==`/`!=` を `Bytes` に許すかは、この ADR では決めない(`Std::Bytes.equals` で足りる)。
- MIR での `Bytes` の扱い(SH4の前に必要)は未決。現在は H001 のまま。
- `Std::Text` の文字列操作(`String` の比較・整列、`String` の部分列)は未決。この ADR は、`Bytes` 経由で書けることだけを示す。
- 組込みの名前の公開範囲(stdlib の中だけに制限するか)は、暫定のまま(現在も `host_*` などは、制限していない)。

## 決定後に起票する実装 Issue(案。まだ起票しない)
1. 5つの組込みと、型検査・評価器・VM・Verifier・`.lbc` への追加(診断code、既存テストの被覆)。
2. `Std::Bytes`(`stdlib/bytes.lm`)と契約テスト(境界、trap、不正UTF-8、固定seedのランダム入力で参照評価器とVMの一致)。
3. `Std::Text`(`stdlib/text.lm`): UTF-8の復号、位置変換、`parse_int`。C0の Lexer の位置計算との差分テスト。
4. 教材 `docs/lessons/`(バイトと文字の区別、Spanのバイト位置と列の違い、連結の費用)。

## 影響
- `docs/spec/` は、この ADR では更新しない(設計書9節の更新は、別に依頼を立てる)。
- ADR 0056 の `write_all`、`self_hosting.md` の SH1・SH2 の前提を、1つ満たす。
- 新しい診断codeは、この ADR では作らない。
