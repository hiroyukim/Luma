# ADR 0072: C1の入口(compiler/main.lm)と Source・Span・Diagnostic のLuma実装(Issue #62、SH2の最初の単位、暫定)

日付: 2026-12-26 / 状態: 承認済み(2026-12-26、luma-cycleが自動承認。ユーザー委任。Issue #62 の実装時の設計判断)。根拠: `docs/spec/self_hosting.md` 7節(SH2)・4節・2節、ADR 0065・0071。`self_hosting.md` 10節の未決(フィールド書込み #33、型パラメータ制約 #36、既定メソッド・継承 #37、保留値のタスク間共有、標準出力書込み失敗、閉じた後の read/write)は確定していない(このADRも触れない)。

## 範囲
- 実装した: `compiler/{main,cli,out,span,source,diagnostic}.lm`。`tokens|ast <file> [--json]` の引数処理とソース読込みまで。Lexer・Parser は後続Issue。
- C0(`lib/`)は変更していない。

## 判断(暫定。後から覆せる)
1. **不変の構造体だけで書く。** `Span`・`Source`・`Location`・`Diagnostic` は作った後に書き換えない。変更は `with_severity`・`with_notes` が新しい値を返す。`Source.line_starts` は `Array[Int]` だが、作成時にだけ積む(書き換える関数を持たない)。フィールド書込み(#33)を使っていない。
2. **名前。** 構造体はグローバル名(`Span`・`Source`・`Location`・`Diagnostic`)、関数は同名のモジュール(`Luma::Span` など)に置く。列挙型の変種名はプログラム全体で1つの名前空間(T005)で、`Error` は `std/error` の構造体なので、重大度の変種は `SevError`・`SevWarning`。
3. **位置計算は C0 と同じ規則。** `Luma::Source.location(s, offset)` は範囲外(`offset < 0` または `offset > bytesize`)で `None`(C0は `ArgumentError`。成功を装う値を返さない)。不正なUTF-8は、C0(Ruby の `scrub`)と同じく、不正な部分列ごとに1文字(Unicode の最大の部分列)と数える。スカラー値の途中を指す位置も同じ。`Std::Text.line_column` は不正なUTF-8を `None` にするので使わず、`decode_scalar` の上に別に書いた。固定seedのランダムなバイト列でC0と全オフセットを比較している。
4. **`Luma::Diagnostic.format` は `Option[String]`。** 位置が範囲外なら `None`(C0は `ArgumentError`)。Span が無い診断は `severity[CODE]: message` で、パス・行・列を付けない(C0と同じ)。
5. **終了コード(未達。needs-decision の根拠)。** Host ABI に `exit` が無い(6節)ので、C1は `main` の `Err`(終了コード1)でしか非0を返せない。C0 は CLI不正・読込み失敗で 2 を返すので、**終了コードは C0 と一致しない**(Issue #62 受け入れ条件1の「終了コード2」は未達)。`Luma::Cli.run` は C0 が返す値(0・2)を返し、`main` が `Err`(終了コード1)に変換する。この変換の1箇所だけが、終了コードの決定後に変わる。
6. **読込み失敗のメッセージ(未達)。** C0 は `luma: cannot read PATH: <Ruby の SystemCallError のメッセージ>`、C1 は fd の失敗のメッセージ(`luma: cannot open PATH: No such file or directory`、Host::Fds 由来)。文言が違う。Ruby の内部メッセージ(`@ rb_sysopen`)を C1 に真似させない。
7. **`main` の `Err` に `error: exit status N ...` が付く。** `luma exec` が `main` の `Err` を `error: メッセージ` として stderr に出すため、C1 の stderr の末尾に1行が付く。C0 の stderr と先頭から一致する(テストは前方一致)。
8. **未対応の表示。** `tokens`・`ast`(中身は後続Issue)と、C1 にまだ無い C0 のサブコマンド(`hir ir run build exec disasm`)は、`luma: X は C1 では未対応です(...)` を stderr に出し、非0。stdout には何も出さない。

## 検証方針
C0を基準にした差分テスト(`test/unit/sh2_*`): Luma の関数を `luma run` でテスト用の入口(`test/fixtures/sh2/probe.lm`)から動かし、`SourceFile#location`・`#slice`・`Span#length`・`Diagnostic#format` と比べる。CLI(`test/integration/sh2_main_cli_test.rb`)は `--disable-gems` の別プロセスで、`build` + `exec` と `run` の一致、stdout が空であること、`exec` が Ruby製コンパイラ部品を読み込まないことを検査する。

## 未決のまま残る点
- 終了コードの選び方(Host ABI に `exit` を足すか、`main` の戻り値で表すか)。判断5。
- 読込み失敗のメッセージを C0 と C1 のどちらに合わせるか。判断6。
