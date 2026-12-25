# ADR 0014: M5の自作ヒープ・ObjRef・マーク&スイープGCの暫定選択(Issue #15)

日付: 2026-12-24 / 状態: 承認済み(2026-12-24、luma-cycleの条件に基づく承認: テスト・RuboCop・CIが通り、固定ワークロードの比が基準 e87ce1a に対し1.17/1.5以下)。設計書7節で決まっていない細部だけを置く。

## 更新履歴
- 2026-12-25: 「構造体は不変なので循環を作れない」の記述を、可変Array導入後の現状に合わせて更新(Issue #49、ADR 0055)。

## 範囲
Issue #15。文字列・Bytes・構造体(ADR 0012・0013)を自作ヒープに載せ、非移動・停止型のマーク&スイープGC、`--gc-stress`、統計、Host一時ルートを実装する。`Array` は未実装なので対象外(ヒープの `kind` と `write_field` で後から拡張できる)。タスク・チャネルのルートはM10、世代別・移動型・並行GCは範囲外。

## 仕様が定めていること(推測なし)
- 即値(Int/Bool/Unit)と `ObjRef(id)` を区別する。Heapは `id → HeapObject(kind, fields, mark)`。IDは再利用しない。
- マークは明示的worklist。ルートは値スタック・ローカル・呼出し引数・グローバル・定数表の参照・Host一時ルート(タスク関係はM10)。
- 割当ては単一のHeap APIを通し、安全点でGCする。stress modeは毎割当てで回収する。
- 統計は回収前後のオブジェクト数、走査数、回収数、論理バイト数、停止時間。

## 暫定決定
- **型**: `Luma::ObjRef`(`id` を持つ凍結Struct)。即値はRubyのInteger/true/false/`UNIT`のまま。`Luma::Heap`(`lib/luma/heap.rb`)、統計は `Heap::Stats` / `Stats::Cycle`。
- **種類**: `:string`、`:bytes`、`:struct`。Stringの内容とBytesの内容は凍結したRuby文字列、構造体は型名とフィールド列(ObjRefか即値)を持つ。値の参照は `fetch`(回収済み・未割当てIDは `Heap::DanglingRef`。IDを再利用しないので曖昧にならない)。`DanglingRef` は実装バグでありtrapや診断ではない。
- **割当て**: `Heap#allocate(kind, payload:, fields:)` だけがオブジェクトを作る(`allocate_string/bytes/struct` は薄い包み)。回収は割当ての**前**に行うので、新しいオブジェクトは回収されない。回収する条件は、stress、または生存数がしきい値(既定1024、回収後は `max(基準値, 生存数*2)`)以上のとき。
- **VMの安全点**: 割当てを伴う命令(`CONST`の文字列・Bytes、`CONCAT`、`TO_S`、`STR_TO_BYTES`、`NEW_STRUCT`)は、オペランドを値スタックに残したまま割り当て、その後に取り除く。このためスタックがルートとなり、Hostの一時ルートは不要。VMのルート供給元は `VM#each_gc_root`(スタック、全フレームのローカル=引数を含む、グローバル)。グローバル変数は言語にまだ無いので空の表。定数表はRubyの値だけでObjRefを持たない(`CONST` が実行時にヒープへ割り当てる。同じ定数でも実行ごとに別オブジェクト)。
- **Host一時ルート**: `Heap#with_temp_roots(*values) { ... }`。ブロックの間だけルート。例外でも外れる。`temp_root_count` が0でなければ外し忘れ。登録漏れは、stress modeで回収され、次の参照が `DanglingRef` になることでテストが検出する。
- **値の戻し方**: VMは実行結果・値スタック履歴・traceでは `Heap#materialize` でRubyの値(String/Bytes/`StructValue`)へ戻す。したがってObjRefは外へ漏れず、評価器・traceの出力は従来と同一。`StructValue` と参照評価器は変更しない(評価器はヒープを使わない基準実装)。
- **論理バイト数**: Stringは UTF-8のバイト数、Bytesはバイト数、構造体は `8 * フィールド数`(`Heap::WORD`)。Rubyの実メモリ量ではない。
- **停止時間**: `Host::Clock#monotonic_ns`(単調時計)で1回の回収(マーク+スイープ)の時間を測る。偽の時計に差し替えられる。Ruby自身のGC時間とは別。
- **走査数**: マークで取り出したオブジェクトの数(到達可能数に等しい)。
- **循環**: 構造体自体は不変だが、可変の `Array`(ADR 0017)が入ったため、`Array` を介して言語から循環を作れる(2026-12-25更新、Issue #49)。マークはworklistと印なので循環に強い。循環ゴミの回収は、`Heap#write_field` を使ったHeap APIレベルのテストに加え、VMで作った循環のテストでも検証する。`materialize` の循環はADR 0055で扱う(戻り辺を `<cycle>` にする)。
- **CLI**: `luma run <file> [--gc-stress] [--gc-stats]`。`--gc-stats` はstderrに合計1行(`gc: allocations=… collections=… scanned=… reclaimed=… pause_ns=…`)と回収ごとの行(`gc[i]: before=… after=… scanned=… reclaimed=… bytes=a->b pause_ns=…`)を出す。通常の出力と終了コードは変わらない。

## 未実装・制約
- Array、タスク・チャネル・スケジューラ保持値のルート(M10)。ファイル等の外部リソースのdefer/close(未実装の機能)。
- 回収はVM命令の割当て時だけ。命令の合間の明示的な回収要求や、`--gc-stats` の時系列は未対応。
- 構造体フィールドの再帰的な `materialize` はRuby再帰。当初は「入れ子の深さは型で有限」としたが、`Array` で循環できるため成り立たない(2026-12-25更新)。循環はADR 0055で検出する。循環でない深い入れ子は、Rubyの再帰の深さに依存する制約として残る。

## 影響
- `docs/spec/` は更新していない。診断codeの追加はない。`docs/dependencies.md` に変更はない(標準ライブラリの追加なし。`Process.clock_gettime` はRuby本体)。
