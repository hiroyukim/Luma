# SH2: `host_exit`(終了コードの選び方と、exit の前に flush する責任)

## 解く問題と理論用語
C1(Luma 製コンパイラ)は、C0 と同じ終了コード(成功0、trap 1、CLI 不正・コンパイルエラー・読込み失敗2)を返す必要がある。`main` の戻り値だけでは、`Err` の終了コード1しか出せない。そこで Host ABI に `host_exit(code: Int): Unit` を足した(ADR 0073、実装の判断は ADR 0074)。

- **終了**: 呼ぶと、その場でプログラムが終わる。戻らない(型は `Unit` だが、次の行は実行されない)。
- **終了コード**: 0〜255。範囲外は対象言語の trap(`LUMA-R008`、終了コード1)で、実装バグではない。
- **`defer` を走らせない**(Go の `os.Exit` と同じ)。巻き戻しではなく、実行をその場で打ち切る。
- **`main` の規則は変えない**: `Err` は `error: メッセージ` と終了1、`Unit`・`Ok` は終了0。`host_exit` は、`main` の外から終了コードを選ぶ必要があるときだけ使う。

## 小さい入力例
```
def main: Int
  host_write(2, to_bytes("usage: luma tokens FILE\n"))  # exit の前に、出したいものを書く
  host_exit(2)                                          # ここで終わる。以降は実行されない
  0
end
```
```sh
ruby -Ilib bin/luma run prog.lm; echo $?     # stderr に usage、終了コード 2
ruby -Ilib bin/luma run --gc-stress prog.lm  # 同じ
ruby -Ilib bin/luma build prog.lm -o prog.lbc && ruby -Ilib bin/luma exec prog.lbc  # 同じ(HOST_EXIT 命令)
```
意図的な失敗例: `host_exit(256)`・`host_exit(-1)` は `LUMA-R008`(終了コード1)。`host_exit("1")` は `LUMA-T001`、`host_exit()` は `LUMA-T009`。

## exit の前に flush する責任
標準出力・標準エラーへの `host_write` は、書込みごとに Host へ渡るので、すでに書いた分は失われない。しかし Luma 側の `BufWriter` などにためた分は、`defer` も走らないので、`host_exit` の前に呼出し側が `flush` する。忘れると、ためた出力が消える。

## 対応するコード
`Builtins.exit!`(範囲検査と `ProgramExit` の送出)、`ProgramExit`(`Trap` を継承しない)、`ExecutionResult#exit_code`、VM の `HOST_EXIT` 命令、`Bytecode::Verifier::FdEffects`、`CLI::Execution#finish_run`。

## 制約と次
- fd の台帳(`Host::Fds#open_handles`)は、通常終了と同じく、閉じ忘れが残る(自動では閉じない)。
- タスク実行中の `host_exit`(子タスクの終了・キャンセル)は M10 の前に決める。MIR 経路は対象外(H001)。
- 使用例: C1 の入口 `compiler/main.lm` は `Luma::Cli.run` の戻り値が非0なら `host_exit(code)` で返す(Issue #71)。`main` の `Err` への変換(終了コード1と `error:` 行)はやめた。
