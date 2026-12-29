# ADR 0126: M10の未決事項(spawnのコピー規則・コピー可能な型・.lbc・命令/診断/デッドロック/Context/defer中のキャンセル)の決定

日付: 2026-12-29 / 状態: **暫定判断**(ユーザーが 2026-12-29 に「M10の未決事項を決めてIssueを起票して」と指示。ADR 0082 の未決1〜4を決める。後から覆せる。覆す場合は新しいADRにする)。**決定のみ。実装は含まない。** `docs/spec/` は、ユーザーの承認の後に別の作業で同期する(このADRでは編集しない)。

根拠: ADR 0082(決定A〜G・未決1〜4)、ADR 0020(defer)・0021(do ブロックと閉包)・0065・0066・0073・0074・0107(Host、`.lbc` の互換追加の前例)、`docs/spec/compiler_blueprint.md` 8.1節・7節・12節 M10・13節、CLAUDE.md 第7節。

## 背景(コードの読み取り)
- 既存の `do` ブロックの閉包は、作ったフレームのローカルをそのまま共有する(`lib/luma/vm/blocks.rb`、`Closure = Struct.new(:entry, :frame)`)。spawn の捕捉は「コピー」と決めた(ADR 0082 B・D)ので、この閉包の仕組みは**使えない**。
- `.lbc` の `FORMAT_VERSION` は 1(`lib/luma/bytecode/serializer.rb`)。診断codeの現在の末尾は T071・R008・V018。

## 決定

### 1. spawn のコピー規則(ADR 0082 未決1)
1. **捕捉は静的に決める**: コンパイラが、spawn ブロックの自由変数(外側のローカル)を求める。ブロック本体は隠し関数(`<spawn@N>`)に**持ち上げ**、捕捉した変数をその先頭の引数にする。子タスクは新しいフレームで始まり、親のフレームを共有しない。`MAKE_BLOCK` は使わない。
2. **いつ**: `TASK_SPAWN` の実行時に、親が**同期的に**コピーする(子が走り出す前。コピーの途中でタスクは交代しない)。
3. **どこまで**: 捕捉した全値を**1つの memo 表**で深くコピーする。捕捉どうしの共有・循環は、コピー先でも保たれる。`String`・`Bytes` は不変なので共有する(コピーしない)。コピー先は子のタスク所有領域。
4. **外側のローカルへの代入を禁止する**: spawn ブロックの中で、外側のローカルへ代入すると `LUMA-T073`(コピーなので親から見えない。通常の `do` ブロックと意味が違うことを黙って許さない)。読み出しと、ブロック内の新しい名前は許す。
5. **結果**: 子の本体の値は、完了時にスケジューラが保持(GCルート)し、`await` の時点で、待つ側のタスク所有領域へ深くコピーする。
6. `Scope` と `Task[T]` は捕捉できない(`LUMA-T072`)。初版では、子から `scope.spawn`(入れ子の起動)はできない。

### 2. コピー可能な型(ADR 0082 未決2)
型検査の組込み規則として、次のように分ける(型パラメータ制約 #36 の後に精密化する)。

| 区分 | 型 | spawn の捕捉・結果・`send` での扱い |
|---|---|---|
| コピー可 | `Int`・`Bool`・`Unit`・`String`・`Bytes`、`Array[T]`・`Map[K, V]`・`Option[T]`・`Result[T, E]`(要素がコピー可)、利用者定義の構造体・列挙型(全フィールドがコピー可。再帰型は不動点で判定) | 深くコピー(不変値は共有) |
| 共有ハンドル | `Channel[T]`(`T` はコピー可)、`Context` | **コピーせず参照を共有する**(通信の端点なので、コピーすると意味がない。タスク間で共有する可変参照は、この2つだけ) |
| コピー不可 | `Task[T]`・`Scope`、関数型・ブロック(第2級)、資源型(`open_resource` で得るハンドル、`File` など fd を持つ型) | 捕捉・結果・`send` の型にすると `LUMA-T074` |

`Channel[T]` の `T` がコピー不可のときも `LUMA-T074`(生成の位置)。

### 3. `.lbc` の `format_version`(未決3)
**1のまま据え置く**(互換追加。ADR 0066・0107 の前例)。新しい命令を含む `.lbc` を古い `luma` が読むと、未知の命令として Verifier が拒否する(現状と同じ)。

### 4. 命令・診断・デッドロック・Context・defer中のキャンセル(未決4)
- **命令(名前は暫定。各Issueが確定して記録する)**: `SCOPE_ENTER`・`SCOPE_EXIT`・`TASK_SPAWN`・`TASK_AWAIT`(Issue 1)、`CHAN_NEW`・`CHAN_SEND`・`CHAN_RECV`・`CHAN_CLOSE`(Issue 4)、`CTX_*`(Issue 7)。Verifier の `LUMA-V` の番号は、V018 の次から、命令の形が決まった Issue で割り当てる。
- **診断**: `LUMA-T072`(Task/Scope の逃避・捕捉)、`LUMA-T073`(spawn ブロックでの外側ローカルへの代入)、`LUMA-T074`(コピー不可の型)、`LUMA-R009`(デッドロック)、`LUMA-R010`(`Channel` の容量が1未満)。
- **スケジューラ**: 命令予算 N の初期値は **1000命令**(VMの生成時の引数で、テストが差し替える。実測の後に調整してよい)。新しい環境変数・CLIオプションは足さない。
- **失敗の伝播(8.1節の細部)**: 子が trap したら、**兄弟と、scope を開いた親の本体も**、次の安全点でキャンセルする。全員が巻き戻って終わった後、scope が親へ失敗を伝える。伝える trap は、TaskId が最小の失敗の code・位置とし、他の失敗も TaskId 順に stderr へ出す。終了コードは通常の trap と同じ。
- **キャンセル**: 安全点(命令予算の境界と待機点)で確認する。キャンセルされたタスクは「巻き戻し」で終わる。trap でも `Err` でもなく、捕まえられない。巻き戻しでは `defer` を、関数終了と同じ逆順で走らせる(ADR 0020、ADR 0082 F)。
- **defer 実行中のキャンセル**: `defer` の本体が走っている間は、そのタスクへのキャンセルを**保留**する(待機点でも解除しない)。巻き戻しの途中で `defer` を飛ばさないため。**制約**: `defer` の本体が無限に待つと、scope が終わらない(全員が待機ならデッドロック診断が出る)。`defer` は短く書く。
- **デッドロック(`LUMA-R009`)**: 全タスクが待機し、期限つき待機(タイマー)・Host I/O待ち・外部イベント源が一つもないときの trap。本文は `deadlock: all tasks are waiting and nothing can wake them`、続けて、タスクごとに `task #N: await #M` / `send on channel` / `recv on channel` を1行ずつ。位置は TaskId が最小のタスクの待機点。期限つき待機があるときは、デッドロックではなく一時的な待機として扱う。
- **`Channel[T]` のAPI**: 生成 `Channel[T](capacity)`(`Map[K, V]()` と同じ形。容量1未満は `LUMA-R010`)。`ch.send(v): Result[Unit, ChannelError]`(満杯なら待機。`close` 後は `Err(Closed)`)、`ch.recv(): Option[T]`(空なら待機。閉じて空なら `None`)、`ch.close(): Unit`(冪等)。`ChannelError` は変種が `Closed` だけの列挙型。
- **`Context`(暫定の最小)**: `Context.background(): Context`、`Context.with_cancel(parent: Context): Context`、`Context.with_deadline(parent: Context, at_ms: Int): Context`(単調時計のミリ秒)、`ctx.cancel(): Unit`(冪等。子のContextへ伝わる)、`ctx.done?: Bool`、`ctx.cause(): Option[CancelCause]`(`CancelCause` は `Canceled` | `DeadlineExceeded`)。タスクのキャンセルも、`Std::Task.current_context()` から同じ型で見える。期限は Host の単調時計(偽の時計に差し替え可)で比べる。詳細は Issue 7 で、この範囲から広げない。

### 5. 制約・未対応(隠さない)
- **M10 は VM だけ**。参照評価器・MIR経路は、協調スケジュールの順序を再現しないので対象外とし、タスクを使うプログラムは「未対応」と表示して拒否する(既存の `LUMA-H001` と同じ扱い)。CLAUDE.md 第7節の「参照評価器との比較」は、M10 の機能には適用できない。代わりに、固定スケジュールでの結果・trap・出力の一致を検査する。
- **Host I/O の待ち**(仕様8.1節: 非ブロッキング化または監視可能なワーカー)は、M10 では**未対応**。Host 呼出しは同期のまま実行され、終わるまで他のタスクは進まない。標準入力のようなブロックする読みはキャンセルできない。決定は、M12(net/http)と合わせて別途行う。
- CPU 並列ではない(M11)。1つのVM内の協調的な並行実行だけ。

## 実装Issue(縦に完成する単位。ADR 0082 の案から、順序を入れ替えた)
1. `Task[T]` と `scope`・`spawn`・`await` の最小(待機点だけで交代、子の trap は全体を即時 trap)
2. 命令予算による交代・偽時計・固定スケジュールのテスト基盤
3. 子の trap で兄弟・親本体をキャンセル、scope の全子待ち、複数失敗の報告、`defer` の巻き戻し
4. `Channel[T]`
5. GC ルートの拡張(チャネルのバッファ・完了タスクの結果)と `--gc-stress`
6. デッドロック診断(`LUMA-R009`)
7. `Context`
8. `host_exit`・`host_take_*` のタスク間の扱い

## 影響
- ADR 0082 の未決1〜4は、このADRで決まる。`docs/spec/compiler_blueprint.md` 8.1節への反映(spawn のコピー規則、キャンセル、デッドロックの文言、Host I/O が未対応であること)は、承認の後に別の作業で行う。
- `docs/diagnostics.md` へ T072〜T074・R009・R010 を載せるのは、それぞれ実装する Issue で行う。
