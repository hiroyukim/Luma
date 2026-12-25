# ADR 0059: `Array` の `len` と `pop`(Issue #51、ADR 0058 決定1の実装)

日付: 2026-12-25 / 状態: 承認済み(2026-12-25、luma-cycleが自動承認。ユーザー委任。ADR 0058 の案Aを実装する範囲の設計判断)。後から覆せる。

## 決定(ADR 0058 決定1の通り。新しい意味は足さない)
- `xs.len(): Int`、`xs.pop(): Option[T]`(空は `None`、trapにしない)。添字の範囲外は従来どおり R003。
- 型検査: 引数の個数違反は T009、`Array` 以外は T001、未知のメソッドは T002、ブロックは T044(既存のcode。新しい診断codeは無い)。`pop` の結果 `Option[T]` は、その場で単相化して列挙型表に載せる(上限 T022 は既存の規則のまま)。
- 評価順は既存のメソッド呼出しと同じ(対象、引数の順。どちらも式の評価後に操作する)。

## バイトコード(ADR 0015 の互換追加)
- `len`: 既存の `ARRAY_LEN`(`each` が使う。ADR 0021)をそのまま使う。命令は足さない。
- `pop`: **新しい命令 `ARRAY_POP` を1つ足す。** 既存の命令列では「配列から取り除く」を表せない(`ARRAY_SET` は長さを変えない)ためで、`NEW_VARIANT` の組合せでは None/Some の分岐とスタックの管理が命令列に散らばり、Verifierも要素型との対応を検査しにくい。
  - オペランドは整数1個(列挙型表の添字)。スタック: 配列 → `Option[T]`。
  - VM: 空なら `None`、そうでなければ末尾を取り除いて `Some`。取り除いた要素は、`Some` の割当て中に回収されないよう値スタックに置いてルートにする(`--gc-stress` のテストあり)。
  - Verifier: オペランドが列挙型表の範囲内(V002)、対象が配列(V012)、スタック不足(V003)、表の項目が対象の要素型 T の `Option[T]` で変種が `Some(T)`・`None` の順(違えば V002)。
- `.lbc`: `format_version` は 1 のまま。オペランドの形(整数)は既存で、新しいopcode名だけが増える。新しいopcodeは旧い読込み側(この命令を知らないVerifier)では未知opcodeとして拒否される(前方互換は無し。ADR 0015「将来のバージョン互換は未決」のまま)。旧い `.lbc` は新しいVerifierで従来どおり読める(後方互換)。

## 範囲外・制約
- MIR対応は範囲外。`len`・`pop` を使うプログラムは `luma ir` / `--via mir` で LUMA-H001 のまま(SH4の前に必要)。
- `Map`(別Issue)、`Set`、`Array` の挿入・削除・部分列は足さない。
- 評価器の `Option` の値は、型引数を持たない雛形名 `Option` の `EnumValue`(既存のコンストラクタと同じ)。

## 影響
- 変更: `typecheck/arrays.rb`、`evaluator/arrays.rb`、`compiler/arrays.rb`、`vm.rb`・`vm/value_ops.rb`、`heap/arrays.rb`、`bytecode/verifier/{array_effects,structure,operands}.rb`。`docs/diagnostics.md`、README、`docs/lessons/m5-arrays.md`。
