# compiler/

Luma製コンパイラ(C1)のLumaソースを置く場所。入口は `compiler/main.lm`(Issue #62、SH2の最初の単位、ADR 0072)。

| ファイル | 内容 |
|---|---|
| `main.lm` | 入口。`host_args()` を `Luma::Cli.run` へ渡し、非0を `Err`(終了コード1)にする |
| `cli.lm` | `tokens|ast <file> [--json]` の引数処理とソース読込み。`tokens` は Lexer、`ast` は Lexer + Parser 前半につなぐ。Parser 前半の範囲外の構文は「未対応」と表示して非0 |
| `out.lm` | 標準エラー(fd 2)への書出し |
| `span.lm`・`source.lm`・`diagnostic.lm` | Span・Source・Location・Diagnostic と、UTF-8の行・列計算、診断の整形 |
| `token.lm`・`lexer.lm`・`inspect.lm`・`token_print.lm` | Lexer(Issue #65、ADR 0077)。`TokenType`(列挙型)・`Token`(構造体)、字句解析、Ruby の `inspect` と同じ表示、`tokens`・`tokens --json` の出力。教材は `docs/lessons/sh2-lexer.md` |
| `ast.lm`・`parser.lm`・`ast_print.lm` | AST と Parser 前半(Issue #66、ADR 0083、暫定)。不変の列挙型 `Node`、再帰下降Parser(`Result` と `try`)、`ast`・`ast --json` の出力。範囲外: struct・enum・module・require・interface・impl・case・defer・do ブロック・`A::b`・`Name.new(...)`。教材は `docs/lessons/sh2-parser.md` |
| `json.lm` | コンパイラ内部用の最小JSON整形器(`Luma::Json.pretty`。C0の `Luma::JsonWriter` とバイト一致、空は `[]`・`{}`。Issue #63・#72、ADR 0075・0078) |
| `vprog.lm`・`vtypes.lm`・`verify_ops.lm`・`verify.lm`・`lbc_read.lm`・`jread.lm`・`rbinspect.lm` | Verifier(Issue #81、ADR 0096・0097・0108、暫定)。検証の入力 `VProg`、型の名前の組み立て・分解、命令の表(66個)、構造検査・流れ検査・型の表・defer とブロックの領域、`.lbc` の読込み(自前の JSON 読込み)、Ruby の `inspect` の表示。「未対応」は無い。`luma exec c1.lbc -- verify FILE.lbc` と、`build` の書出し前の検証。教材は `docs/lessons/sh3-verifier.md` |
| `mono.lm` | ジェネリック関数の単相化と interface/impl の状態(Issue #79、ADR 0103、暫定。特殊化の表・検査待ち・型パラメータの束縛・メソッド表)。境界 `[T: Iface]` は未対応。教材は `docs/lessons/sh3-generics.md` |
| `decls.lm`・`ty.lm`・`typed.lm`・`symbols.lm`・`subset.lm`・`resolver.lm`・`typecheck.lm`・`bytecode.lm`・`codegen.lm`・`lbc.lm`・`build.lm` | `build <file> -o <out.lbc>`(SH3、Issue #75・#76・#77、ADR 0088・0093・0100。`decls.lm` は構造体・列挙型・コンストラクタの宣言表)。型(`Ty`)・型付きの木(`Typed`)・シンボル表と組込み関数の表・範囲の検査・型検査・バイトコード・コード生成・`.lbc` の書出し。範囲は Int・Bool・Unit・String・Bytes・Array・Map。範囲外は「未対応」と表示して非0。教材は `docs/lessons/sh3-core.md`・`docs/lessons/sh3-collections.md` |

実行: `ruby -Ilib bin/luma run compiler/main.lm -- tokens examples/arithmetic.lm`(C0の `tokens` と同じ出力)、`... -- ast examples/arithmetic.lm [--json]`(C0の `ast` と同じ出力。範囲外の構文は未対応と表示して終了コード2)。
Parser 後半(struct・enum・case・module 等)のLuma化は後続の Issue。段階の定義は `docs/spec/self_hosting.md` 7節、進み具合は `docs/selfhost/status.md`、教材は `docs/lessons/sh2-entry-source-diagnostic.md`。

既存のRuby構成(`lib/luma/`)は C0(基準実装)として、そのまま残す。
