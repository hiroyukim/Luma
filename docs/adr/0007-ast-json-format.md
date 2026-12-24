# ADR 0007: `ast` コマンドと `ast --json` の形式(暫定)

日付: 2026-12-24 / 状態: 承認済み(2026-12-24、ユーザー指示。Issue #6 の案Bに基づく)

## 背景
Issue #6-1 の `ast --json` は ADR 0005 で未決のまま残った。Issue #7 の実装に必要なため、#6 の案B(ASTは `{type, span, children}`、spanは `tokens --json` と同じ系統)を暫定として採用する。

## 決定
- `luma ast <file>`: ADR 0002 のノード名による `Program(Add(Int(1), Mul(Int(2), Int(3))))` を1行でstdoutへ出す。
- `luma ast --json <file>`: 各ノードを次のオブジェクトにした木を `JSON.pretty_generate` で出す。
  - `type`: ノード名(`Program/Int/Add/Sub/Mul/Div/Rem/Neg/Pos`)
  - `span`: `tokens --json` と同じ `{source_id, start_byte, end_byte}`
  - `line`, `column`: `tokens --json` と同じ(開始位置の1始まりの行・Unicodeスカラー値単位の列)
  - `children`: 子ノードの配列(葉は空配列。Programは式1つ、単項は被演算子、二項は左・右の順)
  - `value`(Intのみ): 追加した属性。Intは任意精度なので JSON数値ではなく10進文字列とする。
- 構文・字句の診断は `tokens` と同じくstderrへ出し、終了コード2。

## 案Bからの追加
`value` のみ。Intの値は観察に必須で、案Bのスキーマでは表せないため最小限で追加した。他の属性は足していない。

## 影響
`ast --json` の形式が #6 で別に決まったら本ADRを置き換える。仕様書(`docs/spec/`)は更新していない。
