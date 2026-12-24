# M6: defer と終了全経路での資源解放

## 解決する問題と理論用語
関数が開いた資源(ファイルなど)は、関数が**どう終わっても**閉じたい。値を返す・早期 `return`・Err伝播(`try`)・trap のどれでも、閉じ忘れると資源が漏れる(資源リーク)。`defer do ... end` は、その後始末を「開いた直後」に書き、関数の終了時に**登録と逆の順**(後入れ先出し)で実行する仕組み。仕様の根拠は設計書3.4、12節 M6。決めた細部は ADR 0020。

- 逆順: 後に開いた資源が、先に開いた資源に依存していても安全に閉じられる。
- 終了処理の失敗: 後始末が失敗しても、元の失敗を覆い隠さない。**元の失敗**を主とし、後始末の失敗は付加情報(notes)として残す。

## 小さい入力例と変換前後
```ruby
def work(z: Int): Int
  a = open_resource("a")
  defer do
    close_resource(a)
  end
  b = open_resource("b")
  defer do
    close_resource(b)
  end
  10 / z
end

def main: Int
  work(0)
end
```
`work(0)` は `10 / z` でtrap(ゼロ除算)する。それでも、`b`、`a` の順に閉じられる(`luma run` は1で終了し、stderr に `error[LUMA-R001]` を出す)。

バイトコード(`luma build` → `luma disasm`)では、各 `defer` が次の形になる。
```
DEFER 7        ; 登録して、DEFER_END の次(7+1)へ進む
CONST ...      ; 本体: ここは関数の終了時に別に実行される
RES_CLOSE      ; close_resource(b)
POP            ; 本体の値(Unit)を捨てる
DEFER_END      ; 本体の終わりの印(通常は到達しない)
```

## 理論がどのクラス・メソッド・データ構造に対応するか
| 概念 | 場所 |
|---|---|
| 構文 `defer do ... end` | `Parser::Statements#parse_defer`、`AST::Defer`(`lib/luma/ast/defer.rb`) |
| 本体の制約(Unit・return/try禁止) | `TypeChecker::Defer`(T027・T028・T029)、`TypeChecker::Try`(T020)、`Statements#check_return`(T028) |
| 登録(実行時) | VM: `DEFER` 命令と `Frame#defers`(`Deferred` = 入口 + ローカルの写し)、`VM::Defers#register_defer`。評価器: `Evaluator::Defers#eval_defer` |
| 終了時の逆順実行(return・Err伝播) | `VM::Defers#return_from_call`・`run_defers`、評価器の `run_body` |
| trapの巻き戻し | `VM::Defers#unwind`(内側のフレームから)、`VM#run` の `rescue Trap` |
| 追加失敗の付加 | `Trap#attach`(`lib/luma/execution_result.rb`)、`Diagnostic#notes` |
| 資源の窓口(偽I/O) | `Host::Resources`、組込み `open_resource`・`close_resource`(`RES_OPEN`・`RES_CLOSE`) |
| 実行前の検証 | `Verifier::DeferTable`(構造、V016)、`Verifier::Flow#check_defer_end`(スタック) |

要点: `defer` は**登録時のローカルの写し**を見る。ループの反復ごとにハンドルが違っても、各反復の `defer` はその反復のハンドルを閉じる(`test/unit/defer_semantics_m6_test.rb` の `test_defer_in_a_loop_...`)。

## 実行コマンド、期待結果、意図的な失敗例
```sh
ruby -Ilib bin/luma run examples/defer.lm           # 121042
ruby -Ilib bin/luma run examples/defer.lm --trace   # DEFER の登録と、RETURN の後の本体の実行が見える
ruby -Ilib bin/luma build examples/defer.lm -o /tmp/defer.lbc && ruby -Ilib bin/luma disasm /tmp/defer.lbc
```
`--trace` では、`DEFER` の行が登録順に出て、本体の命令(`RES_CLOSE` など)は関数の `RETURN` の行より前に、逆順で出る(`RETURN` の行は、その中で実行したdeferの本体の後に出力される)。登録順と実行順が逆になることを確かめられる。

追加失敗の付加:
```ruby
def work(z: Int): Int
  defer do
    ignored = 1 % z
  end
  10 / z
end
def main: Int
  work(0)
end
```
`luma run` は終了コード1。stderr:
```
file.lm:..: error[LUMA-R001]: division by zero (/)
  note: a deferred block also failed: LUMA-R001: division by zero (%) at [..,..)
```

意図的な型エラー:
- `defer do return 1 end` → `LUMA-T028`
- `defer do y = try(f()) end` → `LUMA-T020`
- `defer do x + 1 end`(Intの値) → `LUMA-T027`
- 式だけのプログラムの `defer`、`defer` の中の `defer` → `LUMA-T029`

## 実装の制約と、次に発展させる点
- タスクのキャンセル時の `defer`(M10)は未実装。
- 資源はメモリ上の偽I/O(`Host::Resources`)。実ファイル・ソケットは Host API の設計とともに別途。
- 一般の `do` ブロック(閉包)は M7 以降。本体の写し取りは、閉包の環境とは別の、`defer` 専用の簡易な仕組み。
- 閉じ忘れの検出(`defer` を忘れた資源の報告)、`defer` の本体のネストは未対応。
