# ADR 0104: SH3 の Host 組込み `host_*` と、標準ライブラリ(`std/io`・`std/file`・`std/fs`・`std/memio`)の `require` を C1(Luma)に移す(Issue #86、暫定)

日付: 2026-12-28 / 状態: **承認済み(2026-12-29、luma-cycle が自動承認。ユーザー委任)**。Issue #86 の実装で、仕様(`docs/spec/`)と既存 ADR に無い判断を、下の決定に記録した。**C0 の挙動は変えない**(C0 の診断・`.lbc`・終了コードは、この Issue の前後で同じ)。ADR 0065(Host ABI)の枠を超える変更(新しい Host 呼出しの追加、名前・型・命令の変更)は無い。ADR 0102 のように C0 の出力を変える決定を含まないので、自動承認の対象になりうる(判断は luma-cycle に委ねる)。根拠: `docs/spec/self_hosting.md` 4節・5節/6節(Host ABI)・7節 SH3・8節、ADR 0065(最小 Host ABI の名前・型)・0066(fd 操作)・0073(`host_exit`)・0074・0088 決定1・0100 決定5(Verifier の暫定挙動)・0102、Issue #86・#78。仕様と ADR 0090 は書き換えない。

## 何を作ったか
ADR 0102 の範囲(module・静的 require・Loader・Resolver)に、**Host の組込み関数 `host_*` 8個**を足した。工程は変えない(字句 → 構文 → Loader → [C1 だけ: 範囲の検査] → Resolver → 型検査 → コード生成 → `.lbc`)。

| 名前 | 署名 | 命令(オペランドなし) |
|---|---|---|
| `host_open` | `(String, Int): Int` | `FD_OPEN` |
| `host_read` | `(Int, Int): Int` | `FD_READ` |
| `host_write` | `(Int, Bytes): Int` | `FD_WRITE` |
| `host_close` | `(Int): Int` | `FD_CLOSE` |
| `host_args` | `(): Array[String]` | `HOST_ARGS` |
| `host_take_error_message` | `(): String` | `HOST_TAKE_ERROR` |
| `host_take_bytes` | `(): Bytes` | `HOST_TAKE_BYTES` |
| `host_exit` | `(Int): Unit` | `HOST_EXIT` |

C0 の `Builtins::FUNCTIONS`(`lib/luma/builtins.rb`)の同名の項目と、署名・命令が同じ。

## 決定
1. **範囲**: 上の表の8個を C1 の範囲内にする(`compiler/symbols.lm` の `supported_builtins`・`host_sig`・`host_opcode`)。型検査(`typecheck.lm` の `check_call`。組込みも利用者の関数と同じ表で引く)・コード生成(`codegen.lm` の `emit_call`。引数を左から右に積み、命令にオペランドを付けない)は、既存の10個の組込みと同じ経路を通る。新しい経路・新しい命令は足していない。診断(T001 型の不一致・T002 未定義・T005 名前の重複・T007 戻り型・T009 引数の個数)は、組込みの表だけで C0 と同じになる。
2. **ADR 0065 の枠**: 名前・署名・命令・引数規則は C0 と一致させただけで、Host ABI に新しい操作を足していない。よって ADR 0065 の見直しは要らない。`host_args` の結果 `Array[String]`、`host_take_error_message` の `String`、`host_take_bytes` の `Bytes` は、C1 の既存の型(`TyArray(TyString)`・`TyString`・`TyBytes`)で表せる。
3. **`open_resource`・`close_resource` は範囲外のまま**: ADR 0020 の資源の窓口で、ADR 0065 の最小 Host ABI(`host_*`)の外にあり、`stdlib/` も `compiler/` も使わない。C1 は引き続き「未対応」と表示して終了コード2(`subset.lm`)。Issue #86 の目的(`std/io`・`std/file` の require)に要らないので、足さない。`examples/defer.lm`・`examples/mir_defer.lm` が C1 で未対応のままなのは、これが理由。
4. **`std/io`・`std/file`・`std/fs`・`std/memio` の `require`**: これらは `host_write` などの `host_*`、`interface`・`impl`(#79)、`defer`(#80)、module・`require`(#78)を使う。#79・#80 と #78 の統合で、残っていた障害は `host_*` だけだったので、決定1で `require "std/io"` 以下が、C0 とバイト一致する `.lbc`・同じ診断・同じ終了コードになる。標準ライブラリroot は ADR 0102 決定2(`stdlib`、作業ディレクトリからの相対)のまま。
5. **Verifier(ADR 0100 決定5)は変えない**: `FD_OPEN`・`FD_READ`・`FD_WRITE`・`FD_CLOSE`・`HOST_ARGS`・`HOST_TAKE_ERROR`・`HOST_TAKE_BYTES`・`HOST_EXIT` は、`verify_ops.lm` の「C0 が受理するが C1 の検証が扱わない」命令の一覧に、既にある。`host_args` の `Array[String]` が載る配列型表(空でない表)も未対応の一覧に入っている。したがって新しい一覧への追加は無く、これらを含む `.lbc` は、C1 が検証せずに書く。C1 が書いた `.lbc` を C0 の `luma verify` が受理することを、テストで確かめる。拡張は #81。
6. **`compiler/main.lm` の `require` 木**: **C1 は `compiler/main.lm` の `require` 木(34ファイル・401,411バイト + 標準ライブラリ)を、最後までコンパイルできない(Issue #86 の受け入れ条件3は未達)。** 実測(2026-12-28。Ruby 3.2.3。他のエージェントと機体を共用した負荷つきの値で、CPU時間を併記):
   - (a) 前半の木(`lexer`・`parser`・`ast_print` と、その `require` の10ファイル・112,293バイト + `std/error`): C1 の `build` が **3分35秒・最大RSS 5.8GB** で完走し、C0 とバイト一致する `.lbc`(2.3MB)を作る(`cmp` で確認。時間とメモリのため通常のテストには入れない)。
   - (b) `require "build"` の木(30ファイル・354,386バイト): 仮想メモリを7GBに制限して実行し、**8分41秒で `NoMemoryError`**。RSS は約7分まで 300MB 台で、読込み(字句・構文)が終わった後の段階(Resolver・型検査・コード生成・`.lbc` の書出しのどれか。未診断)で急増した。
   - (c) `compiler/main.lm`(34ファイル): 制限なしで実行し、**約11分後から RSS が 1.5GB/分で増え、15GB に達した時点で手で中止**した(最大RSS 15.4GB。別の1回は、105分後に外部から強制終了された。原因は未確認で、メモリ不足の可能性がある)。
   「読み切れる」は、(b)(c)の RSS が約7分まで小さいまま、その後に増えることからの推定で、**直接の証拠(Loader の完了の表示)は取っていない**。ADR 0102 決定9の「約8分で、`std/io.lm` の interface で未対応」は、#79・#80・#86 の前の測定で、今回は未対応で止まらず後ろの段階に進む。原因の調査(型付きの木・単相化の表・`Json` の文字列連結のどれがメモリを使うか)と、通常のテストに入れられる大きさへの短縮は、別の Issue にする(提案。C1 自身のコンパイルは #82 の前提)。
7. **構造体のフィールド書込み・`with`・`Std::Regexp`(ADR 0099)は使っていない**(ADR 0079)。

## 決定の根拠・影響
- 決定1〜2は、「型・命令・引数規則を C0 と一致させる」という Issue #86 の受け入れ条件のとおり。表が C0 の `Builtins::FUNCTIONS` と二重になる点(C0 に組込みが増えたら C1 の表も直す)は、status.md の「残る差」に既にある(ADR 0088)。
- テスト: 差分テスト(`test/diff_sh3_host_inputs.rb`。範囲内 VALID・診断 ERRORS・範囲外 UNSUPPORTED・`examples/` 4件・`stdlib/` 4件)、変異テスト(`test/diff_sh3_host_mutations.rb`)、文書の検査を足した。#75〜#80 の入力のうち、`host_args()` を「未対応」の見本にしていた入力(`host_builtin_args` ほか7か所)と、`std/io`・`std/file` を「未対応」の見本にしていた #78 の入力2件は、範囲内になったので、`open_resource`・`close_resource` を見本にするものへ変えた(未対応の仕組みの検査は弱めていない。変異の登録簿の名前は `host_builtin_args` → `host_builtin_close_resource` に直した)。
- 教材: `docs/lessons/sh3-host-builtins.md`。
