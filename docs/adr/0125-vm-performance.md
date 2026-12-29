# ADR 0125: Ruby 製 VM の高速化(Issue #90。段階2は暫定、段階3は提案のみ)

日付: 2026-12-29 / 状態: 暫定(段階2。意味・バイトコード形式・trace・trap を変えない範囲。luma-cycle が検証後に承認できる)。**段階3は「ユーザー承認待ち」で、自動承認の対象外**(下の「段階3」)。根拠: Issue #90、ADR 0118(YJIT を使う常駐 C1)・0090(テスト時間)・0008(VM と trap)・0053(履歴)・0120(ネイティブを主目標に。この ADR は Ruby 製 VM の費用を下げるだけで、ネイティブの方針は変えない)、CLAUDE.md 4節・7節。`docs/spec/` は変えない。測定の条件と値は [docs/vm-performance.md](../vm-performance.md)。

## 問題
C1(Luma 製コンパイラ)の実行・差分テスト・セルフホストの検査はすべて Ruby 製 VM の上で動く。VM は 1秒あたり 約0.76〜1.1M 命令で、全テストの時間(約11〜16分)の大半を占める。

## 段階1: 測定(`bench/vm_bench.rb`)
VM.run の実行だけを同じプロセスで測る道具を追加した(起動・コンパイルを含まない。最小値と命令/秒)。固定ワークロードは3本(再帰・ループ・配列と構造体)。条件・前後の値は [docs/vm-performance.md](../vm-performance.md)。

## 段階2: 決めたこと(意味・形式を変えない。測定で効いたものだけ)
1. **`VM#data` を、リテラルだけの `case` にして、頻度の高い命令を先に分ける**。Ruby はリテラルだけの `case` をハッシュ表で飛ぶが、`when *配列` を含むと前から順に比べる。LOAD_LOCAL・STORE_LOCAL が、複合命令・組込みの展開の後ろにあったのが最大の費用(約2倍)。複合(配列・構造体・列挙型)も直接分けた。
2. **二項演算を `public_send` なしの直接の演算に**する(約5〜6%)。
3. **履歴・trace を、有効なときだけ呼ぶ**(約10%)。出力は変わらない(`VMDispatchTest` が、13本の examples の全 trace と履歴の SHA-256 を、変更前のものと比べる)。
4. **`luma run`/`exec` で、環境変数 `LUMA_YJIT=1` のときだけ、実行の直前に Ruby 標準の YJIT を有効にする**(`Host::Jit`。`lib/luma/host/jit.rb`。**既定は無効**。追修正: 当初は既定で有効だったが、起動費用(短いプログラムで約 +0.05〜0.1秒)で `bench/run.rb` の examples の比が 1.92(基準1.5超)になったため)。YJIT なしのビルドでは何もしない。以下の効果の値は有効にした場合。VM の実行が 約2.7〜4倍、CLI 全体で fib 0.39秒 → 0.10秒、loop 0.72秒 → 0.11秒。短い実行(arithmetic.lm 0.04秒)は変わらない。
   - 外部ライブラリではない(Ruby 本体の標準機能。CLAUDE.md 1節の「外部 VM」ではなく、Ruby 処理系の実行方式)。コード領域のメモリが増える(最大 RSS 約23MB → 約27MB。長く動く常駐で、より大きい。ADR 0118 の注意と同じ)。
- 総合(YJIT なし): fib 0.338秒 → 0.142秒、loop 0.665秒 → 0.187秒、array_struct 0.847秒 → 0.248秒。YJIT あり: 0.197秒 → 0.051秒、0.447秒 → 0.070秒、0.552秒 → 0.093秒。
- 検査の強さは変えない。既存のテストは削除・skip・弱体化していない。

## 採らなかった案(測定による)
[docs/vm-performance.md](../vm-performance.md) の「効かなかった」を参照。`ADD` だけの専用メソッド、trace のときだけフレームを取る、引数の移動のまとめ取り、`CONTROL.include?` のハッシュ化は、いずれも約2%以下(ノイズの範囲)で、入れなかった。`step` へ命令を渡す案は約3〜5%速いが、既存テストが `step(program, index)` を上書きしているので、テストを弱めないために入れなかった。

## 案: YJIT を既定で有効にするか(**ユーザー承認待ち・自動承認の対象外**)
現状は既定で無効(`LUMA_YJIT=1` で有効)。既定の有効化は、短いプログラムの悪化を許すか、起動後の経過時間や命令数で遅延して有効にする(例: 一定の命令数を超えたら `enable`)かの判断を要する。案: (a) 既定無効のまま(現状)、(b) 既定有効(短い examples で約 +0.05〜0.1秒。bench の基準 1.5倍を超えるので、基準の見直しも要る)、(c) 実行が一定の命令数を超えたときに有効にする(未測定)。測定してから決める。承認が無い限り既定は変えない。

## 段階3: 形式に触れる案(提案のみ。**ユーザー承認待ち・自動承認の対象外。実装しない**)
次は、バイトコード形式・命令集合・Verifier・`.lbc` に触れるか、C1 の検査対象を変える。承認が無い限り、実装・マージしない(luma-cycle による自動承認の対象にしない)。
1. **融合命令(スーパー命令)**: `LOAD_LOCAL a; LOAD_LOCAL b; ADD` や `LT; JUMP_IF_FALSE` を1命令にする。命令数が 20〜30% 減る見込み(未測定)。命令集合・Verifier・Disassembler・`.lbc`・C1(Luma 製の Verifier)の変更を伴う。
2. **型付きの算術命令(ADD_INT など)**: 任意精度 Int の演算を、Ruby の Integer に直接渡す。現状の `+` もすでに Integer なので、効果は小さい見込み(未測定)。
3. **命令の整数 opcode 化と、オペランドの事前の展開**(ロード時にデコード済みの表へ): `ins.opcode` のシンボル比較と `operand` の配列の添字を避ける。メモリ内の表現だけなら形式を変えないので、これは段階2に近い。ただし CALL のオペランドの形に触れるなら、ここに入れる。
4. **ヒープのオブジェクトを、`Hash` ではなく配列で引く**(`@objects.fetch(ref.id)`): ObjRef とヒープの内部表現を変える。GC・GCRoots・全テストに影響する。
5. **ネイティブバックエンド(ADR 0120・0121)**: 本質的には、VM の高速化ではなく、別の実行方式。N1 の範囲で進める。

承認の前に必要な測定: 各案の「命令数の変化」と「1命令あたりの時間の変化」を、`bench/vm_bench.rb` で、同じ3つのワークロードで求める。

## 影響
- 追加: `bench/vm_bench.rb`、`bench/vm_workloads/array_struct.lm`、`lib/luma/host/jit.rb`、`test/vm_dispatch_test.rb`、`test/host_jit_test.rb`、`test/adr_vm_perf_docs_test.rb`、`docs/vm-performance.md`、`docs/lessons/vm-performance.md`、この ADR。
- 変更: `lib/luma/vm.rb`、`lib/luma/vm/arithmetic.rb`、`lib/luma/vm/value_ops.rb`(未使用の `compound_op`・`ENUM_OPCODES` を削除)、`lib/luma/cli/execution.rb`(YJIT の有効化)、`lib/luma.rb`(require)。`docs/spec/` は変えない。
- 未実装・制約: プロファイラが無いので、実験による特定。GC のマーク(`Heap#collect`)・`Verifier` の費用は今回測っていない(次の最小タスク)。`--trace` は、大きい配列が値スタックにあると命令数に比例して遅い(出力形式を変えないので触れていない)。
