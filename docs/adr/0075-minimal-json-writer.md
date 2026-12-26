# ADR 0075: コンパイラ内部用の最小JSON整形器の判断(Issue #63、暫定)

日付: 2026-12-26 / 状態: 承認済み(2026-12-26、ユーザーが推奨どおりに決定。既定の書式は ADR 0078 で決定。空コンテナは `[]`・`{}`)。**暫定判断**として後から覆せる。根拠: `docs/spec/self_hosting.md` 3節(キー順の固定)・7節(SH2: `tokens --json`・`ast --json` がC0と一致)、Issue #63。

## 見つかった事実
C0の `JSON.pretty_generate` は、**空の配列・オブジェクトの書式が json gem のバージョンで違う**(Ruby 3.2.3で確認)。

| 値 | json 2.6.3(Ruby同梱。`ruby --disable-gems` のCLI) | json 3.3.2(Gemfile.lock。`bundle exec`) |
|---|---|---|
| `[]` | `[\n\n]`(入れ子では `[\n\n  ]`) | `[]` |
| `{}` | `{\n}`(入れ子では `{\n  }`) | `{}` |

それ以外(2空白の字下げ、`"k": v`、`,\n` 区切り、`\b \f \n \r \t` と他の制御文字の `\u00xx` 小文字16進、`/`・U+007F・U+2028・非ASCIIの素通し)は両版で同じ。
`bin/luma` は gem を読まないので、利用者が実際に得るC0の出力は旧形式。テストと CI は `bundle exec` で新形式の json を読む。

## 決めたこと(暫定)
1. (訂正: ADR 0078 決定1 / Issue #72)`Luma::Json.pretty(v)` の既定は `compact_empty=true`(新形式)。旧形式は `pretty_with(v, false)` で比較用に残す。当初は書式を引数で選び、どちらも「正」と決めなかった。
2. 呼出し側(`tokens --json`・`ast --json` の実装、#64 の差分テスト)が、どちらのC0と比べるかを選ぶ。**どちらを既定にするかは未決**(人の判断。案: C0を `--disable-gems` で動かす基準なら旧形式)。
3. C0側を直す案(`JSON.pretty_generate` を自前の整形に置き換えて、版に依存しない出力に固定する)は、この Issue の範囲外。差分テストの安定のために有力で、別 Issue 候補。
4. 値の型は列挙型 `Json`(`JNull`・`JBool`・`JInt`・`JStr`・`JArr`・`JObj`)。オブジェクトは `JMember{key, value}` の配列で、キー順は挿入順。変種名は T005(変種名は全体で1つの名前空間)のため `J` で始める。
5. 末尾の改行は付けない。C0のCLIは `stdout.puts(...)` で改行を1つ付けるので、出力側が `puts` で同じ1つを付ける。
6. 整数は任意精度(Luma の Int)をそのまま10進で出す。浮動小数点・`NaN`・`Infinity` は値の型に無い(C0の `tokens`/`ast` の出力に出ない)。

## 影響
- `compiler/json.lm` を追加。公開API・Std::JSON(M12)ではない。
- (訂正: Issue #72)既定の書式は ADR 0078 で決まり、C0 は自前整形 `Luma::JsonWriter` に置き換わった。`tokens --json` の実装は書式を決められる。
