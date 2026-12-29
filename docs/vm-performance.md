# Ruby 製 VM の高速化: 測定と結果(Issue #90、ADR 0125)

根拠: Issue #90(段階1 測定、段階2 形式を変えない改善、段階3 形式に触れる案は ADR 案のみ)、[ADR 0125](adr/0125-vm-performance.md)、ADR 0118(YJIT を使う常駐 C1 の実行)、CLAUDE.md 4節・7節。道具: `bench/vm_bench.rb`(VM の実行だけを同じプロセスで測る)。

## 測定の条件(再現手順)
- 日付: 2026-12-29。基準のコミット: `7a97119`(main)。変更後は、このブランチの先頭。
- 機体: 12コア、Linux 6.8、Ruby 4.1.0(`ruby 4.1.0 (2026-12-25 revision 149c31e378) +PRISM [x86_64-linux]`)。メモリ 22GB。
- 負荷: 測定の開始時の load average は 2.5(1分)・4.5(5分)。測定中は他に重い処理が無いことを `ps` で確認した(上位は Claude 本体と gnome-shell だけ)。
- メモリの上限: 測定は `ulimit -v 8000000`(仮想メモリ 約8GB)の下で実行した。最大 RSS は YJIT なしで 約23MB、YJIT ありで 約27MB(`/usr/bin/time -f %M`)。全テストは `ulimit -v 40000000` の下。
- コマンド: `ruby --disable-gems -Ilib bench/vm_bench.rb --runs 7 --json`(YJIT ありは `ruby --yjit ...`)。値は「7回の最小」を、3回繰り返したもの(3回の差は 1% 以内)。
- 各ワークロードの「命令数」は `--trace` の行数と同じ。変更の前後で同じ(命令を減らす最適化ではなく、1命令あたりの時間を縮める)。
- ワークロード: `bench/workloads/fib.lm`(再帰。CALL/RETURN)、`bench/workloads/loop.lm`(while・ローカル・算術)、`bench/vm_workloads/array_struct.lm`(配列・構造体のヒープ割当てと読み出し)。内容を変えると比較が無効になる。

## 段階1: 測定結果(前 = `7a97119`、後 = 段階2の変更後)
`seconds` は VM.run の実行だけ(起動・コンパイルを含まない)。`instr/s` は 1秒あたりの命令数。

| ワークロード | 命令数 | 前 seconds | 前 instr/s | 後 seconds | 後 instr/s | 倍率 |
|---|---|---|---|---|---|---|
| fib.lm | 371,921 | 0.3345〜0.3384 | 約1.10M | 0.1417〜0.1428 | 約2.62M | 約2.4倍 |
| loop.lm | 570,011 | 0.6552〜0.6665 | 約0.86M | 0.1861〜0.1882 | 約3.05M | 約3.5倍 |
| array_struct.lm | 640,807 | 0.8345〜0.8490 | 約0.76M | 0.2478〜0.2487 | 約2.58M | 約3.4倍 |

YJIT を有効にした同じ測定(`ruby --yjit`。`luma run`/`exec` では、環境変数 `LUMA_YJIT=1` のときだけ有効。既定は無効):

| ワークロード | 前 seconds(YJIT) | 前 instr/s | 後 seconds(YJIT) | 後 instr/s | 倍率 |
|---|---|---|---|---|---|
| fib.lm | 0.1966〜0.1998 | 約1.88M | 0.0509〜0.0521 | 約7.2M | 約3.9倍 |
| loop.lm | 0.4473〜0.4485 | 約1.27M | 0.0700〜0.0707 | 約8.1M | 約6.4倍 |
| array_struct.lm | 0.5524〜0.5626 | 約1.16M | 0.0924〜0.0930 | 約6.9M | 約6.0倍 |

CLI 全体(`LUMA_YJIT=1` で YJIT を有効にした `luma run` の実時間。fib・loop・array_struct の「後」は YJIT あり。5回の最小。`/usr/bin/time`、0.01秒の粒度):

| ファイル | 前 | 後 |
|---|---|---|
| fib.lm | 0.39秒 | 0.10秒 |
| loop.lm | 0.72秒 | 0.11秒 |
| array_struct.lm | 0.90秒 | 0.18秒 |
| examples/arithmetic.lm(短い) | 0.04秒 | 0.04秒(YJIT なしの既定の場合) |

注意(追修正): 起動の費用(短いプログラムで1回あたり約 +0.05〜0.1秒)が、短い examples の全体を悪化させ、`bench/run.rb` の基準(1.5倍)を超えた。そのため YJIT は既定で無効にした。長く動くプログラムでだけ `LUMA_YJIT=1 luma run FILE` で有効にする。

## 支配的だった費用(測定と実験から)
プロファイラ(StackProf 等)はこの環境に無い(開発 gem にも入れていない)ので、1箇所ずつ変えて測る実験で求めた。
1. **`data` の `case` に `when *配列` があり、頻度の高い命令(LOAD_LOCAL・STORE_LOCAL)が、その後ろに並んでいた**。Ruby はリテラルだけの `case` をハッシュ表で飛ぶが、`when *COMPOUND`(配列の展開)を含むと前から順に比べる。LOAD_LOCAL は毎回、20個ほどの比較を通ってから `local_or_pop` に着いていた。これで 約2倍。
2. **`step` が、既定では何もしない `record_history_entry` と `trace_line` を、命令ごとに呼んでいた**(メソッド呼出しの費用)。
3. **二項演算が、演算子名の表引き(`ARITHMETIC.fetch`)と `public_send` を通っていた**。
4. 配列・構造体・列挙型の命令が、`compound_op` で `include?` を3回通ってから `array_op` に着いていた。

## 段階2: 採用した変更(いずれも、意味・バイトコード形式・trace・履歴・trap を変えない)
| 変更 | ファイル | 効果(後の seconds の変化、YJIT なし) |
|---|---|---|
| `data` を、リテラルだけの `case`(LOAD_LOCAL・STORE_LOCAL・CONST・POP・二項演算)にし、頻度の低い命令を `rare_data`/`rarest_data` へ分ける | `lib/luma/vm.rb` | fib 0.338→0.162、loop 0.665→0.214、array 0.847→0.325(最大。約2倍) |
| 二項演算を `public_send` から、opcode ごとの直接の演算にする | `lib/luma/vm/arithmetic.rb` | array 0.325→0.309(約5%)、fib 0.162→0.152(約6%)、loop 0.214→0.201(約6%) |
| 配列・構造体・列挙型の命令を、`rare_data` のリテラルの `case` で直接分ける | `lib/luma/vm.rb` | array 0.309→0.268(約13%)。fib・loop は変化なし |
| `record_history_entry`・`trace_line` を、有効なときだけ呼ぶ | `lib/luma/vm.rb` | array 0.268→0.240、fib 0.153→0.135、loop 0.201→0.176(約10%) |
| `LUMA_YJIT=1` のとき、`luma run`/`exec` が実行の直前に YJIT を有効にする(`Host::Jit`。既定は無効) | `lib/luma/host/jit.rb`、`lib/luma/cli/execution.rb` | VM の実行 約2.7〜4倍(上の YJIT の表)。CLI 全体では fib 0.18秒 → 0.12秒(YJIT のみ、変更前の VM) |

## 効かなかった(入れなかった)案
- **`ADD` だけを専用のメソッドに分ける**(`binary_add`): fib 0.1621→0.1616、array 0.3252→0.3180(約2%。ノイズの範囲)。後の「opcode ごとの直接の演算」に置き換えた。
- **`executing = @frames.last` を、trace のときだけ取る**: array 0.2404→0.2369、fib 0.1346→0.1341(約1%以下。ノイズの範囲)。入れなかった。
- **`call` の引数の移動を、`arity.times` のブロックから `@stack.pop(arity)` にまとめる**: fib 0.1346→0.1353(変化なし)。入れなかった。
- **`CONTROL.include?` を、ハッシュの `key?` に替える**: fib 0.3376→0.3315(約2%。ノイズの範囲)。入れなかった。
- **取得済みの命令を `step` へ第3引数で渡す(同じ命令を2度引かない)**: 約3〜5%速い(fib 0.1435→0.1378)が、既存のテスト(`C1ScaleHelpers::CountingVM`)が `step(program, index)` を上書きして命令数を数えているので、シグネチャを変えると壊れる。テストを弱めず、入れなかった。
- **trace による命令数の計測**: 大きい配列がスタックにあると、`trace_value` がその配列を毎行 `materialize` するので、命令数に比例して遅くなる(2000要素の配列で 4分以上)。これは VM の既存の性質で、今回は変えない(`--trace` の出力形式を変えないため)。ワークロードは小さい配列にして避けた。

## 段階3(提案のみ。実装しない)
[ADR 0125](adr/0125-vm-performance.md) の「段階3」を参照。
