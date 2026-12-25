# ADR 0050: interface/impl とメソッド呼出しのHIR・MIR化(Issue #42)

日付: 2026-12-25 / 状態: 承認済み(2026-12-25、luma-cycleが自動承認。ユーザー委任。性能: 固定ワークロード比1.00、examples比1.03)。根拠は設計書3.3節・9節・12節 M7/M8、ADR 0026(静的解決・`Type@Iface.method`・孤児規則)、ADR 0035・0039・0044・0047。

## 範囲
これまで宣言の位置で `LUMA-H001` にしていた `interface` と `impl`、およびメソッド呼出し `value.name(args)` を、HIR→MIR→(バイトコード→VM | MIRインタプリタ)の経路で扱う。範囲外(型パラメータ制約 #36、既定メソッド・継承 #37、バイトコードVM・Verifier・.lbcの命令追加、e-graph)には触れない。

## 設計(新しいHIR/MIRの節点・命令は作らない)
ADR 0026 第2節のとおり、型検査が `impl` のメソッドを `Type@Iface.method` という名前のトップレベルの関数(先頭に暗黙の `self`)へ下げ、`value.name(args)` を `Call(Type@Iface.method, [value, args...])` に置き換える。つまり型検査の出力(TypedNode)はすでに「interfaceもimplも無い、平坦な関数の並び」で、**HIR以降はインターフェースを知る必要がない**。必要な変更は、`HIR::Lowering#reject_unsupported_items` が `InterfaceDef`・`ImplDef` を H001 にせず飛ばすことの1か所だけである。
1. **関数表**: 下げた関数 `Rect@Shape.area` が、通常の関数としてHIR・MIR・バイトコードの関数表に載る。名前は表示・格納だけの名前で、意味を持たない(ADR 0047と同様)。`luma hir`/`luma ir` の表示は名前をそのまま出す。
2. **`self`**: 通常の第1仮引数(局所変数)。型は impl の対象の型(構造体は `Ref[Rect]`、列挙型は `Ref[Tag]`)で、型表に載る。構造体・列挙型の下げ方(ADR 0035・0039)をそのまま使う。
3. **呼出し**: 評価順は左から右(対象、引数)。Spanはメソッド呼出し全体。trap(除算・再帰上限・引数内のtrap)のcode・メッセージ・Spanは、AST経路・参照評価器と一致する(差分テストで確認)。
4. **GC**: メソッド呼出しは通常の関数呼出しなので、`self`・引数・戻り値の `Ref` は既存のルート規則(ADR 0035・0039)で守られる。gc-stressの差分テストで確認する。
5. **動的ディスパッチは導入しない。** ADR 0026 は解決を静的と決めており(インターフェースを型として使うことは T067、型パラメータ制約は未決)、実行時に実装を探す場面が生じない。Rubyのメソッド探索は使わない。インターフェース型の値・型パラメータ制約が決まった時点で、動的な方式(vtable・辞書渡しなど)を先にADRで決める(ADR 0051)。

## 暫定判断
1. 宣言そのもの(interface・impl)はHIRに載せない。下げた関数だけを載せる。使われないインターフェース・implの関数も下げる(ADR 0047第5項と同じ。到達可能性による削減はしない)。
2. 診断codeは追加しない。範囲外は、`Bytes` などHIR/MIRの型表に載らない型を使うメソッド・構造体が従来どおり使用位置で H001(Reader/Writer契約 `examples/interfaces.lm` は `Bytes` を使うので H001)。型パラメータ制約・既定メソッド・継承は前段で構文・型検査の診断になり、HIRには届かない。

## 検証
`test/unit/hir_interface_m8_test.rb`(関数表・self・Call・Span・範囲外H001)、`mir_interface_differential_m8_test.rb`(参照評価器・AST経路VM・MIR VM/インタプリタ・SSA・最適化・gc-stress・固定seed)、`test/integration/ir_interface_cli_m8_test.rb`(`luma hir|ir|run --via`)。

## 影響
- 既存テスト3件(「structへのimpl」「enumへのimpl」「interfaceはH001」)を、本ADRの新しい仕様(通る)へ置き換えた。意図は同じ「範囲の線引きをテストで固定する」で、線の位置を移した。
- 変更は `lib/luma/hir/lowering_statements.rb` の1か所。教材 `docs/lessons/m8-interfaces.md`、例 `examples/mir_interface.lm`。
