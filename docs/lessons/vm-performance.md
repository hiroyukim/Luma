# 教材: Ruby 製 VM を速くする(測定してから直す)

## 解くべき問題と用語
スタック VM の速度は「1命令あたりの時間(ディスパッチの費用)」で決まる。命令を取り出して、種類を判定し、処理へ飛ぶ。この判定が遅いと、どの命令でも遅い。用語: ディスパッチ(命令の振り分け)、ホットパス(頻繁に通る経路)、JIT(実行時に機械語へ変える。Ruby の標準機能 YJIT)。

## 小さい例: 変換の前後
前: `case op` の中に `when *配列` があり、LOAD_LOCAL(最頻出)は、20個ほどの比較の後ろ。後: リテラルだけの `case` を先頭に置く。Ruby は、リテラルだけの `case` を表引き(定数時間)で飛ぶので、最頻出の命令が先に決まる。

```ruby
case ins.opcode
when :LOAD_LOCAL then ...   # 頻度の高い命令だけを、リテラルで先に分ける
when :ADD, :SUB, :MUL then ...
else rare_data(...)         # 頻度の低い命令は後ろの別メソッドへ
end
```

## 対応するクラス・メソッド
- `Luma::VM#data` / `#rare_data` / `#rarest_data`(`lib/luma/vm.rb`): ディスパッチ。
- `Luma::VM::Arithmetic#binary`: 二項演算(`public_send` を避ける)。
- `Luma::Host::Jit.activate`(`lib/luma/host/jit.rb`): `luma run`/`exec` で YJIT を有効にする。
- `bench/vm_bench.rb`: VM の実行だけを測る道具。

## 実行コマンドと期待結果
```sh
ruby --disable-gems -Ilib bench/vm_bench.rb --runs 5
ruby --yjit --disable-gems -Ilib bench/vm_bench.rb --runs 5
```
出力例(この環境): `fib.lm 0.1378s 371921 instr 2699962 instr/s`。YJIT ありで約3倍(`fib.lm 0.0498s`)。値は機体で変わる。比べるときは、同じ機体で、前後を同じ条件(負荷・メモリ上限)で測る。`docs/vm-performance.md` に、条件と前後の値がある。

意図的な失敗例: 命令数(`instr`)が変わったら、最適化ではなくコード生成が変わった印。`VMDispatchTest` は fib.lm の命令数 371,921 と、examples の trace の SHA-256 を固定している。

## 進め方の原則
1. 先に測る(条件を記録する)。プロファイラが無ければ、1箇所ずつ変えて測る。
2. 1回に1つだけ変える。効かなかった変更は入れず、記録に残す(ノイズの範囲は、最小値を3回測って確かめる)。
3. 出力(値・trace・trap)が変わらないことを、前の実装から取ったゴールデンで確かめる。

## 制約と発展
- 命令の形式(バイトコード)を変える案(融合命令など)は、仕様・Verifier・C1 に影響するので、ADR 0125 の段階3として提案にとどめ、ユーザーの承認を待つ。
- 発展: GC のマークやヒープの `Hash` の費用を測る。ネイティブバックエンド(ADR 0120)は、この VM の速度の問題を別の方式で解く。
