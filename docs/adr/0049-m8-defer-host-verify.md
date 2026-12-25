# ADR 0049: deferのMIR検証・分類とHost資源組込みの範囲(Issue #39)

日付: 2026-12-25 / 状態: 承認済み(2026-12-25、luma-cycleが自動承認。ユーザー委任。性能: 固定ワークロード比1.00、examples比1.03)。根拠は設計書3.4・6節(副作用の分類 may_trap / reads_state / writes_state / io)・7節(明示的close/defer)、CLAUDE.md 第7節(最適化は評価順・副作用・trapを保存する)、ADR 0020・0030・0040・0048。

## 範囲
ADR 0048(`defer` のMIR化)の検証器・最適化器の分類と、Hostを使う組込みのうちHIRが受ける最小の範囲を決める。

## 暫定判断
1. **Hostを使う組込みは `open_resource`・`close_resource` だけをHIR/MIRに入れる。** Issue #39 の受け入れ条件が「HIRで Host 組込みを許す最小限」で、defer の目的(資源の解放)を試すのに要る最小限がこの2つだから。ADR 0030 の方針(Hostを使う組込みはH001)の例外であり、他(`host_write_line`・`host_read_text`・`host_take_text`・`host_error_message`・`to_bytes`・`byte_length`・`byte_array`)は引き続き `LUMA-H001`。`Std::IO`・`Std::FS`(ADR 0047)は範囲外のまま。範囲を広げる場合は、別ADRで根拠を示す。
2. **MIR: `ResourceOp(dest, type, op, source)`。** `op` は `:open`(String → Int のハンドル)か `:close`(Int → Unit)。バイトコードでは既存の `RES_OPEN`・`RES_CLOSE` に下げ、MIRインタプリタは `Host::Resources`(偽I/O。注入できる)を呼ぶ。開いていないハンドルのcloseはその命令が `LUMA-R005`(Spanは呼出し。VMと同じ)でtrapする。CFGの辺にはしない(配列の範囲外・`VariantField` と同じ。ADR 0034・0039)。
3. **副作用の分類(`MIR::Optimizer::Effects`)。**
   - `DeferPush`: `writes_state: true, io: true`(may_trapではない。登録はtrapしない)。登録は、関数の終了時に本体が実行される約束を作るので、消す・並べ替えると、終了時の実行(順序・資源のclose)が変わる。したがって removable でない。`foldable` でない。
   - `ResourceOp`: `may_trap: true, writes_state: true, io: true`。openは結果が未使用でもHostの状態を変えるので消さない。closeは未開のハンドルでtrapするので、まとめて may_trap とする。
   この分類で、dead-code は DeferPush・ResourceOp を消さず、それらが読む値(登録時の写し・ハンドル)も生かす。const-fold が登録時の値を定数へ畳んでも、本体へ渡す値(定数)は保たれる。登録の順序は、最適化の前後で変わらない(最適化は命令の並べ替えをしない。ADR 0028)。
4. **MIR検証(診断code、`docs/diagnostics.md`)。**
   - `LUMA-M017`: `DeferPush` の呼出し先が無い・`defer_body` でない・引数の個数や型が仮引数と合わない・登録の結果や本体の戻り型が Unit でない。
   - `LUMA-M018`: `defer_body` の関数を `Call` で呼ぶ、または `defer_body` の中に `DeferPush`(ADR 0020 T029: deferのネストは禁止)。
   - `ResourceOp` の入出力の型の不一致は、既存の `LUMA-M008`(型の不一致)。
   M019〜M021 は未使用。これらはコンパイラの内部不変条件なので、利用者のプログラムの誤りでは起きないはず(CompileError)。
5. **SSA**: `DeferPush` は値(Unit)を定義し、登録時の値を読む普通の命令。SSA構築・名前変更・Phi・支配関係の検証は変えない(`Operands.replace` が `arguments` の置換に対応した)。本体の関数も普通の関数としてSSA化・最適化される。

## 未実装・制約
- 実ファイル・ソケットの資源(ADR 0020のまま、メモリ上の偽I/Oだけ)。閉じ忘れの検出。
- `ResourceOp` の `open` の引数はStringだけ(型検査済み)。名前は暫定(ADR 0012)。
