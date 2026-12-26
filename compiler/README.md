# compiler/

Luma製コンパイラ(C1)のLumaソースを置く場所。入口は `compiler/main.lm`(Issue #62、SH2の最初の単位、ADR 0072)。

| ファイル | 内容 |
|---|---|
| `main.lm` | 入口。`host_args()` を `Luma::Cli.run` へ渡し、非0を `Err`(終了コード1)にする |
| `cli.lm` | `tokens|ast <file> [--json]` の引数処理とソース読込み。中身は「未対応」と表示して非0 |
| `out.lm` | 標準エラー(fd 2)への書出し |
| `span.lm`・`source.lm`・`diagnostic.lm` | Span・Source・Location・Diagnostic と、UTF-8の行・列計算、診断の整形 |
| `json.lm` | コンパイラ内部用の最小JSON整形器(`Luma::Json.pretty`。C0の `JSON.pretty_generate` とバイト一致。Issue #63、ADR 0075) |

実行: `ruby -Ilib bin/luma run compiler/main.lm -- tokens examples/arithmetic.lm`(未対応と表示して終了コード1)。
Lexer・Parser などのLuma化は後続の Issue。段階の定義は `docs/spec/self_hosting.md` 7節、進み具合は `docs/selfhost/status.md`、教材は `docs/lessons/sh2-entry-source-diagnostic.md`。

既存のRuby構成(`lib/luma/`)は C0(基準実装)として、そのまま残す。
