# M8: SSA構築・検証器・基本最適化

## 解決する問題と理論用語
可変ローカル(`LoadLocal`/`StoreLocal`)のMIRは、「この値はどこで決まったか」が読みにくく、最適化がしにくい(同じ名前が何度も書き換わる)。**SSA(静的単一代入)**は、全ての値を**ちょうど1回**だけ定義する形にする(設計書6節、ADR 0028)。合流点では、どの辺から来たかで値を選ぶ **phi** を使う。
- **支配**: ブロックAが、entryからBへの全ての経路上にあるとき「AはBを支配する」。**直近支配ノード(idom)**を親にした木が**支配木**。
- **支配辺境**: Aが支配する範囲の「すぐ外側」の合流点の集合。ローカルを代入するブロックの支配辺境に、phiを置く。
- **名前変更**: 支配木を深さ優先にたどり、ローカルごとの「いまの値」のスタックで、読み(Load)を値に置き換える。
- **pruned SSA**: 後で読まれないローカルにはphiを置かない(生存解析)。
- **SSA検証器**: 一意定義、使用が定義に**支配される**こと、phiの入力が前任ブロックと1対1であること。
- **最適化の順序**: 定数畳み込み → 到達不能削除 → コピー伝播 → 不要計算削除。そして**値だけでなく評価順・副作用・trapを保存**する(CLAUDE.md 第7節)。
- **phiの除去**: VMには `phi` が無いので、辺の上の**並列コピー**に戻す。後続が複数あるブロックから合流ブロックへの辺(**critical edge**)には、中継ブロックを挟む。

## 小さい入力例と変換前後
```ruby
def main: Int
  i = 0
  s = 0
  while i < 3
    s = s + i
    i = i + 1
  end
  s
end
```
`luma ir`(可変ローカル。抜粋): ループヘッダ `bb1` は `load i`、本体は `load s / load i / add / store s`。

`luma ir examples/….lm --ssa`(抜粋。`store`/`load` が消え、ループヘッダに変数ごとのphiができる):
```
function main#s0() -> Int [ssa]
  bb0 (entry):
    v0 = const 0 : Int
    v2 = const 0 : Int
    jump bb1
  bb1:
    v4 = phi [bb0: v0, bb2: v11] : Int      # i: 入口では0、本体から戻ると v11
    v5 = phi [bb0: v2, bb2: v8] : Int       # s
    v7 = lt v4, v6 : Bool
    branch v7, bb2, bb3
  bb2:
    v8 = add v5, v4 : Int
    v11 = add v4, v10 : Int
    jump bb1
  bb3:
    return v5
```
`--opt` は、使われない `const ()`(Unit値)を消し、ログに残す:
```
[dead-code] main remove-unused
  before: v9 = const () : Unit
  after:  (removed)
  reason: v9 is never used, and the instruction cannot trap or write state
```

### 定数畳み込みと到達不能削除(`examples/opt.lm`)
`luma ir examples/opt.lm --opt` では、`scale = 2 + 3` が `const 5` に畳まれ、`scale > 4` も定数 `true` になって分岐が `jump` に変わり、偽の腕(`total / (scale - 5)`)のブロックが `unreachable-blocks` で消える。各段階が `[pass名] 関数 規則` と before / after / reason で残る。

### 未使用の除算は消さない
```ruby
def f(a: Int, b: Int): Int
  unused = a / b
  7
end
```
`--opt` の後も `v4 = div v0, v1` と、`b == 0` の判定の分岐、`trap division-by-zero (/)` が残る。`f(1, 0)` はtrapする(結果が未使用でも)。一方、`x = 0` のように**定数に伝播した**除数は、0判定が畳まれて必ず通る辺になり、trapは(同じSpan・メッセージで)そのまま起きる。

## どのクラス・メソッドに対応するか
| 理論 | 実装 |
|---|---|
| 支配木・idom・支配辺境 | `MIR::Dominance`(`idom`、`children`、`frontier`、`dominates?`) |
| phi挿入・名前変更・pruned SSA | `MIR::SSABuilder`(+ `SSALiveness`、`SSARename`)。命令 `MIR::Phi`/`MIR::Param`、`Function#form == :ssa` |
| SSA検証器 | `MIR::Verifier`(`verifier_ssa.rb`): M005 一意定義、M009 形式、M010 phiと前任の対応、M011 phiの位置、M012 使用の支配 |
| phiの除去・critical edge | `MIR::CriticalEdges.split`、`BytecodeGen`(辺上の並列コピー)、`Interpreter`(phiを入るときに同時に読む) |
| 最適化 | `MIR::Optimizer`(`ConstFold`/`UnreachableBlocks`/`MergeBlocks`/`CopyPropagation`/`DeadCode`) |
| 最適化ログ | `Optimizer::LogEntry`、`LogPrinter`、`MIR::Printer#describe` |
| 差分テスト | `test/unit/ssa_differential_m8_test.rb`(8経路。固定seed。MIRインタプリタに燃料) |

## 実行コマンドと期待結果
```sh
ruby -Ilib bin/luma ir examples/opt.lm --ssa          # phiとparamを持つSSA。[ssa] の印が付く
ruby -Ilib bin/luma ir examples/opt.lm --opt          # 最適化後のMIR + optimization log
ruby -Ilib bin/luma run examples/opt.lm --via ast     # 20
ruby -Ilib bin/luma run examples/opt.lm --via ssa     # 20(SSA→バイトコード→VM)
ruby -Ilib bin/luma run examples/opt.lm --via opt     # 20(最適化後→バイトコード→VM)
ruby -Ilib bin/luma run examples/opt.lm --via opt-interp   # 20(最適化後をMIRインタプリタで)
```
どの経路も `20`。ゼロ除算のtrapは、全経路で同じcode・位置・メッセージ(終了コード1)。

意図的な失敗:
- 文字列などの範囲外の構文は、`--ssa`・`--opt` でも `LUMA-H001`(終了コード2)。
- 壊したSSAは検証器が拒否する(`test/unit/ssa_verifier_m8_test.rb`・`ssa_verifier_dominance_m8_test.rb`)。例: 片方の腕で定義した値を合流後に使う → M012、phiの入力が前任と合わない → M010。

## 実装の制約と、次に発展させる点
- 対象はMIRと同じ範囲(Int/Bool/Unit・ローカル・if/while・関数)。ヒープ値・配列アクセスなどの `may_trap` 分類は、型が増えてから。
- 呼出しは消さない(純粋・停止の解析が要る)。関数をまたぐ最適化、GVN、ループ最適化、スロットの共有(レジスタ割付)は未実装。
- バイトコードは素朴(値ごとにslot、コピーを省略しない)。命令数は減るが、速度は計測していない(未計測の高速化を主張しない)。
- `merge-blocks` はIssueの列挙に無い追加(出力を読みやすくするため。ADR 0028 判断6)。
- 次: e-graph(M9)。小さい純粋Int領域から、探索上限と適用理由のログ付きで。
