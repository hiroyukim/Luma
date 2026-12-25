# ADR 0062: Bytes と String の組込み5つ(Issue #53、ADR 0057 決定1の実装)

日付: 2026-12-25 / 状態: 承認済み(2026-12-25、luma-cycleが自動承認。ユーザー委任。ADR 0057 の案Aを実装する範囲の設計判断)。後から覆せる。

## 決定(ADR 0057 決定1の通り。新しい意味は足さない)
`bytes_get(Bytes, Int): Int`、`bytes_slice(Bytes, Int, Int): Bytes`(開始位置・長さ、コピー)、`bytes_concat(Bytes, Bytes): Bytes`、`bytes_from_array(Array[Int]): Bytes`、`string_from_utf8(Bytes): Option[String]`。名前は暫定のまま。stdlib の中の使用を想定するが、公開範囲は制限しない(`host_*` などと同じ)。引数は左から右に評価してから範囲を検査する。

## 暫定判断(この ADR で決めたこと)
1. **trap の診断codeは、`Array` の範囲外(LUMA-R003)を流用せず、新しいcodeを2つ作る。** R003 の意味は「配列の添字」で、診断文・教材・差分テストがそれを前提にしている。Bytes の範囲違反は stdlib の別の層(`Std::Bytes`)で扱うので、codeで区別できるほうが原因を追いやすい。ADR 0025 が将来のために予約した R006〜R009 の先頭2つを使う。
   - **LUMA-R006**: `bytes_get` の位置、または `bytes_slice` の開始位置・長さの範囲外(`bytes_slice` は `0 <= start`、`0 <= len`、`start + len <= 長さ`。`len == 0` でも `start > 長さ` は範囲外)。Spanは呼出し式。
   - **LUMA-R007**: `bytes_from_array` の要素が 0〜255 でない。Spanは呼出し式。
   - 位置・長さ・要素は任意精度の `Int` で来るので、桁あふれによる誤判定は無い(巨大な値は範囲外として R006・R007)。不正なUTF-8 は trap ではなく `None`(ADR 0057 決定1)。
2. **新しい命令を5つ足す(ADR 0015 の互換追加)。** `BYTES_GET`・`BYTES_SLICE`・`BYTES_CONCAT`・`BYTES_FROM_ARRAY`・`STR_FROM_BYTES`。理由: 既存の命令(`STR_TO_BYTES`・`BYTES_SIZE`・`BYTES_TO_ARRAY` と配列命令)の組合せでは、Bytes の部分列・連結・Array からの構築・UTF-8 の検査を表せない。既存の1引数の組込み命令の枠(引数1個・結果1個)にも収まらない(2〜3引数、結果が `Option`)。
   - オペランドは `STR_FROM_BYTES` だけが列挙型表の添字(整数1個)、ほかはなし。スタック(左が先に積む): `BYTES_GET`: Bytes・Int → Int、`BYTES_SLICE`: Bytes・Int・Int → Bytes、`BYTES_CONCAT`: Bytes・Bytes → Bytes、`BYTES_FROM_ARRAY`: `Array[Int]` → Bytes、`STR_FROM_BYTES`: Bytes → `Option[String]`。
   - 名前が `STR_FROM_UTF8` でなく `STR_FROM_BYTES` なのは、.lbc の opcode 名の形式が `[A-Z_]` だけで数字を許さないため(形式を広げる互換変更は避けた)。
   - Verifier: 引数の型違いは V012、スタック不足は V003、オペランドの形・範囲外は V002(`STR_FROM_BYTES` の表の項目が `Option[String]` で変種が `Some(String)`・`None` の順でないのも V002。`ARRAY_POP` と同じ検査)。
   - VM: 割当てを伴う命令は、オペランドを値スタックに残したまま割り当て、最後に取り除く。`STR_FROM_BYTES` は生成した String を値スタックに置いて(ルート)から `Some` を割り当てる(`--gc-stress` のテストあり)。
3. **`.lbc`: `format_version` は 1 のまま。** オペランドの形は既存(整数か無し)で、新しい opcode 名が増えるだけ。旧い `.lbc` は新しいVerifierで従来どおり読める(後方互換)。新しい命令を含む `.lbc` を旧い読込み側に渡すと未知の opcode として V001 で拒否される(前方互換は無し。ADR 0015「将来のバージョン互換は未決」のまま)。
4. **`string_from_utf8` の結果型 `Option[String]` は、呼出し式の位置でその場で単相化して列挙型表に載せる**(`pop` と同じ)。コンパイラは表の添字を `STR_FROM_BYTES` のオペランドにする。
5. **UTF-8 の検査は Ruby 標準の `String#valid_encoding?` を使う。** 過長な符号(C0・C1 先頭、E0 80..9F、F0 80..8F)、サロゲート(U+D800〜DFFF)、U+10FFFF 超、途中で切れた列、孤立した継続バイトを不正とする。U+FFFE などの非文字は有効(仕様が拒否を求めていない)。0〜255の各1バイトと境界の2バイトの組合せを、Rubyの判定と一致させるテストを置いた。
6. 評価器の値: Bytes は不変の BINARY 文字列、Option は型引数を持たない雛形名 `Option` の `EnumValue`(既存のコンストラクタと同じ)。範囲の規則とUTF-8の検査は `Builtins::ByteFunctions` 1か所に置き、参照評価器とVMが共有する。

## 範囲外・制約
- MIR対応は範囲外。これらの組込みを使うプログラムは `luma ir` / `--via mir` で LUMA-H001 のまま(SH4の前に必要)。
- `Std::Bytes`・`Std::Text` モジュール、バイト列リテラル、`find`/`split`/`starts_with` の組込み、`Bytes` への `==`/`!=`(従来どおり T001)は足さない。
- `bytes_slice`・`bytes_concat` はコピーで、O(n)。ループ内の連結は O(n²) になる。`Array[Int]` に貯めて `bytes_from_array` で一度に作る(ADR 0057 決定3)。

## 影響
- 追加: `lib/luma/byte_functions.rb`、`vm/bytes_ops.rb`、`bytecode/verifier/bytes_effects.rb`。変更: `builtins.rb`、`typecheck/expressions.rb`、`compiler/statements.rb`、`evaluator/statements.rb`、`vm/value_ops.rb`、`vm.rb`、`execution_result.rb`、`bytecode/verifier/{effects,structure}.rb`。
- `docs/diagnostics.md`(R006・R007)、README、`docs/lessons/m5-strings.md`。
