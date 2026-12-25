# M5: 自作ヒープとマーク&スイープGC

## 解決する問題と理論用語
実行中に作った文字列や構造体は、使われなくなったら回収したい。どのオブジェクトが「まだ使われるか」は、**ルート**(値スタック・ローカル・引数・グローバル・Hostの一時値)から参照をたどって**到達可能**かで決める(到達可能性)。**マーク&スイープ**は、(1) ルートから到達できるオブジェクトに印を付け(mark)、(2) 印のないものを捨て(sweep)る。**非移動**はオブジェクトの場所(ID)を変えず、**停止型**は回収中にプログラムを止める。根拠は設計書7節、決めた細部は ADR 0014。

実際のRubyオブジェクトのメモリ解放はRubyのGCが行う。ここで自作するのは「対象言語から見た寿命」の判断。

## 小さい入力例と変換前後
`ObjRef` は即値(Intなど)と区別された参照で、IDは再利用しない。

```text
スタック: [ref#3]          ヒープ: #1 "a"   #2 "b"   #3 Box(ref#1, 7)
                                   (ref#2 はどこからも参照されない)
mark: ref#3 を印 → fields の ref#1 を印        走査数=2
sweep: #2 を捨てる                              回収数=1
結果: #1 #3 が残る。以後 ref#2 を読むと DanglingRef
```

循環ゴミ(構造体は不変だが、可変のArrayを介して言語からも作れる。Heap APIの `write_field` でも作れる):

```text
a → b → a   (ルートからは誰も指さない)   mark: 何も印が付かない  sweep: a, b を両方捨てる
```
参照カウントでは回収できない循環も、到達可能性なら回収できる。

## 理論と実装の対応
| 理論・概念 | 実装 |
|---|---|
| 参照と即値の区別 | `Luma::ObjRef`(`lib/luma/obj_ref.rb`)、即値はRubyのInteger/true/false/`UNIT` |
| ヒープ(id → オブジェクト) | `Luma::Heap`(`lib/luma/heap.rb`)、`Heap::HeapObject` |
| 割当ての単一の入口 | `Heap#allocate`(`allocate_string/bytes/struct` は包み) |
| 明示的worklistのマーク | `Heap#mark`(Ruby再帰を使わない。10万段の連鎖でも動く) |
| スイープ | `Heap#sweep`(印の無いオブジェクトを表から削除し、印を戻す) |
| ルート | `VM#each_gc_root`(`VM::GCRoots`)、`Heap#with_temp_roots`(Host一時ルート) |
| 安全点 | 割当て命令で、オペランドを値スタックに残したまま割り当てる(`VM::ValueOps`) |
| stress mode | `Heap.new(stress: true)`、CLIの `--gc-stress` |
| 統計 | `Heap::Stats`、`Stats::Cycle`、CLIの `--gc-stats` |

## 実行コマンドと期待結果
```sh
ruby -Ilib bin/luma run examples/structs.lm                       # 36
ruby -Ilib bin/luma run --gc-stress examples/structs.lm           # 36(通常実行と同じ)
ruby -Ilib bin/luma run --gc-stress --gc-stats examples/structs.lm
```
最後のコマンドのstderr(停止時間の数値は実行ごとに変わる):
```text
gc: allocations=4 collections=4 scanned=5 reclaimed=1 pause_ns=39811
gc[0]: before=0 after=0 scanned=0 reclaimed=0 bytes=0->0 pause_ns=15365
gc[3]: before=3 after=2 scanned=2 reclaimed=1 bytes=35->19 pause_ns=7683
```
`before/after` は回収前後のオブジェクト数、`scanned` はマークで走査した数、`reclaimed` は回収数、`bytes` は論理バイト数(文字列はUTF-8バイト数、構造体は8*フィールド数)、`pause_ns` は停止時間。`--gc-stress` は毎割当てで回収するので、割当て回数と回収回数が等しくなる。それでも値は通常実行と同じになる(それが「ルートが漏れていない」確認になる)。

## 意図的な失敗例(Host一時ルートの漏れ)
Hostの処理がRubyのローカル変数にだけObjRefを持ったまま、次の割当てでGCが走ると、そのオブジェクトは回収される。

```ruby
heap = Luma::Heap.new(stress: true)
first = heap.allocate_string("first")
heap.allocate_string("second")   # first は未登録なので回収される
heap.string(first)               # => Luma::Heap::DanglingRef
```
正しくは `heap.with_temp_roots(first) { heap.allocate_string("second") }` で、ブロックの間ルートにする。`DanglingRef` は実装バグを示す内部エラーで、対象言語のtrapではない。IDを再利用しないので、回収済みIDが別のオブジェクトを指して誤動作することはなく、確実に検出できる。

## 実装の制約と次の発展
- 対象は文字列・Bytes・構造体。`Array` は後のIssueで追加済み(ADR 0017。`kind` と `Heap#write_field` が拡張点)。
- タスク・チャネル・スケジューラ保持値のルートはM10。世代別・移動型・並行GCは、バリアとルート更新の不変条件を別に設計してから。
- しきい値は暫定(既定1024、回収後は生存数の2倍)。計測にもとづく調整はしていない。性能の改善は主張しない。

## 循環を持つ値の表示
`struct Node` の `kids: Array[Node]` に自分自身を `push` すると、`Node` から `kids` を経て `Node` へ戻る循環ができる。GCのマークは印を付けるので止まるが、値をRubyの値へ戻す `Heap#materialize` は、展開中の経路に戻った辺を `Luma::CycleValue` にして止める(ADR 0055)。`luma run --trace` では `Node([<cycle>])` のように出る。共有しているだけの値(循環ではない)は展開される。言語から作った循環ゴミも、到達できなければ `collect` で回収される(`test/unit/heap_cycle_test.rb`)。
