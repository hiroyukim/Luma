# セルフホストの進み具合(C0の機能ごと)

根拠: `docs/spec/self_hosting.md` 4節・7節、ADR 0065・0068。更新日: 2026-12-26(SH2 の最初の単位)。
「移植済み」は、Luma製コンパイラ(C1)で同じ機能が動き、C0と観察結果が一致した(8節の差分テスト)ことを指す。今は1つも無い。

## C0 のモジュール

| 機能(C0のモジュール) | 状態 | 理由・メモ |
|---|---|---|
| Lexer(`lib/luma/lexer*`) | 未移植 | SH2 の対象。Span はUTF-8バイト位置で一致させる。`Std::Text.decode_scalar` は用意済み(ADR 0063) |
| Parser / AST(`parser*`、`ast*`) | 未移植 | SH2 の対象。不変ASTをLumaの構造体と列挙型で書く。構造体のフィールド書込みは未決(spec 10節の1) |
| 診断(`diagnostic`、`span`、`source`) | 部分的に移植(2026-12-26、Issue #62、ADR 0072) | `compiler/{span,source,diagnostic}.lm`。位置計算(UTF-8多バイト・CRLF・不正なUTF-8含む)と `format` はC0との差分テストで一致。終了コードはC0と一致(`compiler/main.lm` が `host_exit` で返す。Issue #71、差分テストあり)。読込み失敗の文言もC0と一致(Issue #70、ADR 0073 決定2、差分テストあり)。Lexer・Parser が未移植のうちは「移植済み」にしない |
| Resolver(`resolver*`) | 未移植 | SH3 の対象。`Map` は用意済み(ADR 0061)。MIR対応が未実装(H001) |
| Loader(`loader`) | 未移植 | SH3 の対象。`File` 型(SH1)が前提 |
| TypeChecker(`type_checker`、`typecheck/`) | 未移植 | SH3 の対象。サブセットで先行する |
| Compiler(`compiler*`、AST→バイトコード) | 未移植 | SH3 の対象。既定経路(AST→バイトコード)に合わせる |
| Verifier(`bytecode/verifier*`) | 未移植 | SH3 の対象 |
| Serializer(`bytecode/serializer*`、`.lbc` 書出し) | 未移植 | SH3 の対象。決定的な出力(3節)はC0で導入済み(ADR 0068) |
| HIR / MIR / SSA / 最適化 / e-graph(`hir*`、`mir*`) | 未移植 | SH4 の対象(採用分) |
| Evaluator(参照評価器) | 未移植(Ruby製のまま) | 基準実装として残す。C1の対象かはSH4で決める |
| VM(`vm*`) | 未移植(Ruby製のまま) | spec 1節: Luma製VMは範囲外 |
| Heap / GC(`heap*`) | 未移植(Ruby製のまま) | spec 1節: 実行基盤はRuby |
| Host(`host/`、Host ABI) | 未移植(Ruby製のまま) | spec 1節。fd 操作・`host_args` は実装済み(ADR 0066・0067)。`host_exit(code)` も実装済み(Issue #69、ADR 0073・0074、暫定。C1 の入口は #71 で切替済み) |
| 差分テスト基盤(C0/C1) | 用意(Issue #64、ADR 0076) | `test/diff_harness.rb`、`rake diff:short|full|mutate`。`tokens`・`tokens --json`・`ast`・`ast --json` の4形態。C1 の Lexer・Parser が無いので、現在は全件「未対応」(合格にしない)。変異の登録簿は空 |
| JSON整形(`JSON.pretty_generate` の使用箇所、`cli.rb`・`ast_printer.rb`) | 部分的に移植(2026-12-26、Issue #63、ADR 0075、暫定) | `compiler/json.lm`(コンパイラ内部用の書出しのみ。パーサ・Std::JSON は範囲外)。C0の出力とバイト一致(差分テストあり)。空の配列・オブジェクトの書式が json gem の版で違うため、書式を引数で選ぶ。どちらを既定にするかは未決。`tokens --json`・`ast --json` 自体は未移植 |
| CLI(`cli*`) | 入口のみ(Issue #62) | `compiler/{main,cli}.lm` が `tokens` と `ast`(`<file> [--json]`) の引数処理とソース読込みまで。中身は未対応と明示して非0。他のサブコマンドは未移植 |

## 段階ごとの前提

- SH0(この段階): 決定的な `.lbc`、`exec` がコンパイラ部品を読み込まない検査、`bootstrap/`・`compiler/`・この表。
- SH1: `File` 型・バッファ・`read_line`・`read_text` の置換・`puts` の fd 1 化・札方式の廃止は実装済み(ADR 0069〜0071、暫定)。`copy`・`BufReader[R]` は #36 の後。
- SH2〜SH4: 上の表の「未移植」を、段階ごとに「移植済み」へ更新する。
