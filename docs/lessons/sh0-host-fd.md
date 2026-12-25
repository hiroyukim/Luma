# SH0: Host の fd 操作(戻り値は Int、失敗は値、偽I/O)

## 解く問題と理論用語
セルフホスト(Lumaでコンパイラと標準ライブラリを書く)には、OS資源に触れる最小の窓口が要る。Hostは低水準の操作だけを持ち、行読み・`read_all`・バッファなどはLuma側で書く(docs/spec/self_hosting.md 6節、ADR 0065)。

- **Host境界**: Luma のプログラムは、Ruby のオブジェクトを直接触らない。組込み(`host_*`)が `lib/luma/host/` の窓口(`Host::Fds`)を呼ぶ。窓口は注入できるので、テストは偽I/Oに差し替える。
- **fd(ファイル記述子)**: Int の番号。0・1・2 は標準入力・標準出力・標準エラーで、最初から開いている。ファイルは 3 から。
- **失敗は値**: 戻り値は Int。0以上が成功(fd・バイト数・0)、負が失敗で `-r` が種別コード(1 NotFound、2 PermissionDenied、3 InvalidInput、7 Closed、8 Other。4〜6 は Luma が作る)。trap にしない。
- **取り出し関数**: 失敗のメッセージ(`host_take_error_message`)と読んだバイト列(`host_take_bytes`)は、別に1回だけ取り出す。組込みが返せる値を Int にそろえるための設計。
- **部分read/write**: `host_read` は要求より少なく返してよく、0 は EOF。`host_write` は 0〜長さを返す。進捗0の扱いは Luma 側(`write_all`)の責務で、Host は返すだけ。

根拠: ADR 0065 決定1・2、ADR 0056・0060、暫定判断は ADR 0066。

## 小さい入力例
```
def main: Int
  fd = host_open("data.txt", 0)      # mode 0=読み、1=書き(切詰め)、2=追記
  n = host_read(fd, 100)             # 読んだバイト数。0 は EOF、負は失敗
  data = host_take_bytes()           # 読んだバイト列(1回だけ)
  host_close(fd)                     # 閉じ忘れは Host::Fds#open_handles で検出
  missing = host_open("none.txt", 0) # NotFound → -1
  n * 10 + (0 - missing)
end
```
```sh
printf abc > data.txt
ruby -Ilib bin/luma run prog.lm              # → "31"(n=3、missing=-1 なので 3*10+1)
ruby -Ilib bin/luma run --gc-stress prog.lm  # 同じ結果
```
意図的な失敗例: `host_write(1, "text")` は `LUMA-T001`(2番目の引数は Bytes。`to_bytes("text")` を使う)。`host_open("a")` は `LUMA-T009`(引数の個数)。閉じた fd への `host_read` は trap ではなく `-7`(Closed)を返す。

## 理論はどのコードに対応するか
| 理論 | 実装 |
|---|---|
| Host の窓口・注入 | `lib/luma/host/fds.rb`(`Host::Fds.new(stdin:, stdout:, stderr:, file_system:, args:)`)、`Host::FileSystem#open` |
| fd の台帳(閉じ忘れの検出) | `Host::Resources`(`first: 3`)、`Fds#open_handles`・`#closed` |
| 種別コード | `lib/luma/host/fd_errors.rb`(`KIND_CODES`、OSのエラーからの対応) |
| 組込みの型 | `lib/luma/builtins.rb`(`FUNCTIONS`、`FD_OPCODES`) |
| 命令と検証 | `FD_OPEN` など7命令、`bytecode/verifier/fd_effects.rb`、`.lbc` の `format_version` は 1 のまま |
| GCのルート | `vm/host_ops.rb`(`fd_op`、`allocate_strings`) |

## 実装の制約と次に発展させる点
- 取り出す対象が無いときは空を返す(暫定、ADR 0066)。fd の状態・向きの違いのコードも暫定。
- MIR化は未対応(`luma ir` は `LUMA-H001`)。`luma exec` への引数の受け渡し(`host_args` に値を入れる)は別Issue。
- 次: `File` 型(`Reader`/`Writer`/`Closer` の `impl`)、`read_all`・`write_all`・`read_line`、札方式の廃止(SH1)。
