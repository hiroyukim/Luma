# SH3: Host 組込み(`host_*`)と、標準ライブラリ(`std/io`・`std/file`)の `require` を C1 に移す(Issue #86)

根拠: `docs/spec/self_hosting.md` 4節・5節/6節(Host ABI)・7節 SH3・8節、[ADR 0065](../adr/0065-host-abi-selfhost.md)・[ADR 0073](../adr/0073-host-exit-and-read-error-message.md)・[ADR 0104](../adr/0104-sh3-host-builtins-and-stdlib-require.md)(暫定)。

## 解決する問題と理論用語
- **Host ABI**: Luma のコードが OS(ファイル・標準入出力・引数・終了)に触れる窓口を、小さな固定の組込み関数 `host_*` 8個に絞る(ADR 0065)。標準ライブラリのロジック(`puts`・`File`・`read_all` など)は Luma で書き、OS 操作だけを Host に渡す。
- **組込み関数の表**: 組込みは、利用者の `def` と同じ表に入る名前と署名(引数の型の列と結果の型)、それを実行する VM の命令(オペランドなし)の対。型検査は署名で呼出しを検査し、コード生成は引数を左から右へ積んでから命令を出す。C0(`lib/luma/builtins.rb`)と C1(`compiler/symbols.lm`)の表は、名前・署名・命令が同じでなければ、`.lbc` がバイト一致しない。
- **成功と失敗の表現**: Host は例外ではなく `Int` を返す。0以上が成功(値または個数)、負が失敗で `-r` が種別コード。失敗のメッセージは `host_take_error_message()`、読んだバイト列は `host_take_bytes()` で取り出す(ADR 0065 決定1)。
- C1 が `std/io` を `require` できるかは、(1)組込みの表、(2)Loader が標準ライブラリroot から読む、の2つに分けて考える。後者は #78 で済み、前者(この Issue)が足りなかった。

## 小さい入力例と変換前後
```
def main: Int
  host_write(1, to_bytes("hi\n"))
end
```
C0・C1 とも、`CONST`(1)・`CONST`("hi\n")・`STR_TO_BYTES`・`FD_WRITE`(オペランドなし)・`RETURN` を出す。`host_write` は署名 `(Int, Bytes): Int`。`to_bytes` は `(String): Bytes`。

| 組込み | 署名 | 命令 |
|---|---|---|
| `host_open(path, mode)` | `(String, Int): Int` | `FD_OPEN` |
| `host_read(fd, max)` | `(Int, Int): Int` | `FD_READ` |
| `host_write(fd, bytes)` | `(Int, Bytes): Int` | `FD_WRITE` |
| `host_close(fd)` | `(Int): Int` | `FD_CLOSE` |
| `host_args()` | `(): Array[String]` | `HOST_ARGS` |
| `host_take_error_message()` | `(): String` | `HOST_TAKE_ERROR` |
| `host_take_bytes()` | `(): Bytes` | `HOST_TAKE_BYTES` |
| `host_exit(code)` | `(Int): Unit` | `HOST_EXIT` |

`require "std/io"` を含む入力は、`std/io.lm` の `puts` が `host_write` を呼ぶので、これで C1 が最後までコンパイルできる。

## どのクラス・メソッド・データ構造に対応するか
| 理論 | C0(Ruby) | C1(Luma、`compiler/`) |
|---|---|---|
| 組込みの署名の表 | `Builtins::FUNCTIONS`(`Spec`) | `symbols.lm` の `host_sig`・`builtin_sig`(`FnSig`) |
| 組込みの命令の表 | `Spec#opcode` | `symbols.lm` の `host_opcode`・`builtin_opcode` |
| 範囲の検査(扱える組込み) | (全部扱う) | `symbols.lm` の `supported_builtins`、`subset.lm` の `scan_call` |
| 呼出しの型検査 | `TypeChecker` の組込みの署名の表(利用者の関数と同じ表) | `typecheck.lm` の `check_call`(`Symbols.find`) |
| 命令の生成 | `Compiler` の `emit_call`・`emit_builtin` | `codegen.lm` の `emit_call` |

型検査・コード生成の経路は、既に10個の文字列・Bytes の組込みで使っている経路をそのまま使う。新しい経路は足していない。

## 実行コマンドと期待結果
```sh
ruby --disable-gems -Ilib bin/luma build compiler/main.lm -o /tmp/c1.lbc     # C0 が C1 を作る
cat > /tmp/p/main.lm <<'LUMA'
require "std/io"
def main: Int
  puts("hello")
  0
end
LUMA
ruby --disable-gems -Ilib bin/luma exec /tmp/c1.lbc -- build /tmp/p/main.lm -o /tmp/c1out.lbc   # リポジトリのルートで
ruby --disable-gems -Ilib bin/luma build /tmp/p/main.lm -o /tmp/c0out.lbc
cmp /tmp/c0out.lbc /tmp/c1out.lbc                                                    # 一致(終了コード0)
bundle exec ruby -Ilib:test test/integration/sh3_host_diff_test.rb
bundle exec ruby -Ilib:test test/integration/sh3_host_mutation_test.rb
```
標準ライブラリは、C1 を動かす作業ディレクトリの `stdlib/`(ADR 0102 決定2)。

## 意図的な失敗例
- `host_write(1, "x")`: `LUMA-T001`(第2引数は `Bytes`)。`host_close()`: `LUMA-T009`。`def main: Int` の本体が `host_args()`: `LUMA-T007`。`def host_write(...)`: `LUMA-T005`。診断の code・位置・文言は C0 と一致する。
- `open_resource("x")`・`close_resource(h)`: C1 は「未対応」と表示して終了コード2(ADR 0020 の資源の窓口で、最小 Host ABI の外。`stdlib/` も使わない)。成功を装わない。
- 変異テスト: `host_write` の署名を `(Int, String)` にする、`host_read` の命令を `FD_WRITE` にする、命令にオペランドを付ける、などの誤りを C1 に入れると、差分テストが全件を検出する。

## 実装の制約と、次に発展させる点
- `open_resource`・`close_resource` は未対応のまま。`examples/defer.lm`・`examples/mir_defer.lm` は C1 で未対応。
- Verifier(#81)は変えていない(ADR 0100 決定5)。`FD_*`・`HOST_*` の命令と、`host_args` の `Array[String]` が載る配列型表は、「未対応」の一覧に入っていて、C1 の `build` は検証せずに `.lbc` を書く。C0 の `luma verify` が、C1 の `.lbc` を受理することをテストで確かめる。拡張は #81。
- 全機能の自己コンパイルではない。固定点(C0→C1→C2→C3)は #82。
