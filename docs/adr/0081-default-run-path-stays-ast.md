# ADR 0081: `luma run` の既定経路は、AST→バイトコードのまま維持する(Issue #44、案A)

日付: 2026-12-26 / 状態: 承認済み(2026-12-26、ユーザーが、推奨どおりに決めて ADR に記録するよう指示)。**暫定判断**として記録し、後から覆せる。**決定のみ。実装は含まない。** 根拠: ADR 0027・0028・0052(HIR・MIR・SSA)、ADR 0057・0062(Bytes の MIR 対応は未決)、`docs/spec/compiler_blueprint.md` 12節 M8、`docs/spec/self_hosting.md` 4節・7節(SH3・SH4)・103行目。

## 背景(確認した事実)
- 49本の `.lm`(リポジトリ直下の `examples/`・`compiler/`・`stdlib/`・`bench/`・`test/fixtures`)を、AST 経路と `--via mir|ssa|opt` で比較した。実行できる31本のうち、26本が AST と同一で、5本が H001(`Bytes` 起因)。H001 を除けば、差が出たプログラムは0。`compiler/main.lm` も H001(`Source` が `Bytes` フィールドを持つため)。
- Issue #44 の本文(`try`・`defer`・`do`・ジェネリクス・`interface`・`module` が H001)は古い。ADR 0041〜0052 で、MIR 対応済み。現在の H001 は、ほぼ `Bytes`(と、`self_hosting.md` 59行目の `Map`・`Array` の `len`・`pop`)。
- 性能は、`fib.lm` の1回の計測(参考値)で、AST 0.46秒、MIR 1.82秒、opt 1.47秒。

## 決定
- **既定経路は、AST→バイトコード→VM のまま維持する。MIR 経路は、`--via` の明示選択だけ。** AST 経路は、基準実装(オラクル)として残す(設計書184行目、セルフホストの差分テストの要件)。
- 入力によって、黙って経路が変わる自動フォールバック(案B)は、採らない。経路を明示する。
- `self_hosting.md` 103行目(C1 の出力経路は、まず C0 の既定経路に合わせる。HIR→MIR→SSA は SH4)と、この決定は、矛盾しない。#44 は、SH3 を止めない。

## 切替を再検討する条件(SH4 の後、実測してから)
1. `Bytes` の MIR 化(ADR を新設し、`to_bytes`・`byte_length`・`byte_array` を MIR の命令にする)。`Map`・`Array` の `len`・`pop` の MIR 化。いずれも SH4 の前提なので、案を変えても、必要になる。
2. 全 `examples/` の、AST と MIR の一括差分テスト(stdout・終了コード・trap)を CI に置く。
3. 性能が、AST 比のしきい値内(しきい値は、実測してから、ユーザーが決める)。
4. 診断コード・`--trace`・`--gc-stats` の差の一覧と、教材の更新。
5. `.lbc` の互換性と、基準の `.lbc` が変わることへの対応(差分テスト基盤 ADR 0076 の期待値、または基準を `--via ast` に固定)。

## 影響
- #44 は、決定を記録して、クローズする。#44 の本文の現状記述の更新は、Issue のコメントで行う。
- 実装 Issue の候補(SH4 の前に必要になるもの): `Bytes` の MIR 化、`Map`・`Array` の MIR 化、一括差分テスト、経路別の性能測定(`bench/`)。いまは起票しない。
