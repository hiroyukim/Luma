# 教材: Lumaで書くコンパイラの入口と位置計算(SH2の最初の単位、Issue #62、ADR 0072)

## 解決する問題と理論用語
コンパイラ自身をLumaで書く(セルフホスト)ために、フロントエンドの土台を先にLumaへ移す。土台は次の3つ。
- **Source**: パスと本文(UTF-8のバイト列)と、行の開始バイト位置の一覧。
- **Span**: ソース上のUTF-8バイト位置の半開区間 `[start_byte, end_byte)`。行・列は持たない。
- **Diagnostic**: 安定した `code`・重大度・メッセージ・`primary_span`・`notes`。表示のときだけ、Span の開始位置を「1始まりの行・Unicodeスカラー値単位の列」にする。

バイト位置(内部の正本)と、行・列(表示用)を混ぜないことが要点。列は「バイト数」でも「見た目の文字数」でもなく、Unicodeスカラー値の数。

## 小さい例
`あい` の位置3(2文字目の先頭)は 1行2列。`a\r\nb` の位置3 は 2行1列(CRLF の CR は前の行に含まれ、LF の直後が次の行の開始)。`😀` は4バイト1スカラー値で、位置4 は 1行2列。
```sh
printf 'a\r\nあい' > /tmp/in.txt
# 位置計算の差分テストの入口(テスト専用)を使う例は test/unit/sh2_source_location_test.rb
ruby -Ilib bin/luma run compiler/main.lm -- tokens /tmp/in.txt   # 期待: (Issue #65 の前は未対応と表示して終了コード2。今は Lexer が動く。ast は未対応のまま)
```

## どのコードに対応するか
| 理論 | 場所 |
|---|---|
| Span(半開区間) | `compiler/span.lm` の `struct Span`、`Luma::Span` |
| 行の開始位置、バイト位置から行・列 | `compiler/source.lm` の `Luma::Source.starts_of`・`location`(二分探索 `line_index`) |
| 不正なUTF-8の数え方 | `Luma::Source.scrubbed_length`・`invalid_run`(Ruby の `scrub` と同じ。ADR 0072 判断3) |
| 診断の整形 `path:line:col: error[CODE]: message` と notes | `compiler/diagnostic.lm` の `Luma::Diagnostic.format` |
| 入口と引数 | `compiler/main.lm`、`compiler/cli.lm`(`host_args()`、`Std::File` で読込み) |
| 診断は stderr へ | `compiler/out.lm`(fd 2 への `host_write`) |

不変の構造体として書く(フィールド書込みを使わない)。変更は新しい値を返す(`with_notes`)。

## 実行コマンドと期待結果
```sh
ruby --disable-gems -Ilib bin/luma build compiler/main.lm -o /tmp/c1.lbc
ruby --disable-gems -Ilib bin/luma exec /tmp/c1.lbc -- tokens examples/arithmetic.lm
# (Issue #65 の前: stderr に tokens は未対応と表示、終了コード2。今は C0 と同じ出力。ast は未対応で終了コード2)
ruby --disable-gems -Ilib bin/luma exec /tmp/c1.lbc -- bogus
# stderr: luma: unknown command: bogus と USAGE(C0と同じ文面)
```

## 意図的な失敗例
- 存在しないファイル: `luma: cannot read PATH: No such file or directory`(C0 と同じ文言。ADR 0073 決定2、Issue #70。権限なしは `Permission denied`、ディレクトリは `Is a directory`)。
- 位置が本文の範囲外: `Luma::Source.location` は `None`(C0 は例外。実装バグを成功に見せない)。

## 制約と次の発展
- 終了コードは `compiler/main.lm` が `host_exit(code)` で返す(Issue #71、ADR 0073・0074)。C0 と同じく CLI不正・読込み失敗・未対応は 2 で、`error: exit status N` の行は出ない。
- Lexer は Issue #65(`docs/lessons/sh2-lexer.md`)で実装した。Parser は後続の Issue で、`ast` は引数処理とソースの読込みまでで、成功を装わない。
- 差分テストは C0 を基準にする(`test/unit/sh2_*`)。移植済みにするのは、後続Issueの `tokens --json`・`ast --json` の全件一致の後。
