# compiler/

Luma製コンパイラ(C1)のLumaソースを置く場所。入口は `compiler/main.lm`(Issue #62、SH2の最初の単位、ADR 0072)。

| ファイル | 内容 |
|---|---|
| `main.lm` | 入口。`host_args()` を `Luma::Cli.run` へ渡し、非0を `Err`(終了コード1)にする |
| `cli.lm` | `tokens|ast <file> [--json]` の引数処理とソース読込み。`tokens` は Lexer につなぐ。`ast` は「未対応」と表示して非0 |
| `out.lm` | 標準エラー(fd 2)への書出し |
| `span.lm`・`source.lm`・`diagnostic.lm` | Span・Source・Location・Diagnostic と、UTF-8の行・列計算、診断の整形 |
| `token.lm`・`lexer.lm`・`inspect.lm`・`token_print.lm` | Lexer(Issue #65、ADR 0077)。`TokenType`(列挙型)・`Token`(構造体)、字句解析、Ruby の `inspect` と同じ表示、`tokens`・`tokens --json` の出力。教材は `docs/lessons/sh2-lexer.md` |
| `json.lm` | コンパイラ内部用の最小JSON整形器(`Luma::Json.pretty`。C0の `Luma::JsonWriter` とバイト一致、空は `[]`・`{}`。Issue #63・#72、ADR 0075・0078) |

実行: `ruby -Ilib bin/luma run compiler/main.lm -- tokens examples/arithmetic.lm`(C0の `tokens` と同じ出力)。`ast` は未対応と表示して終了コード2。
Parser などのLuma化は後続の Issue(#66 以降)。段階の定義は `docs/spec/self_hosting.md` 7節、進み具合は `docs/selfhost/status.md`、教材は `docs/lessons/sh2-entry-source-diagnostic.md`。

既存のRuby構成(`lib/luma/`)は C0(基準実装)として、そのまま残す。
