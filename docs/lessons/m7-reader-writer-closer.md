# M7: Reader・Writer・Closer(部分read/write、EOFと失敗、進捗0)

## 解く問題と理論用語
入出力は「1回の呼出しで全部は終わらない」ものとして設計する。

- **部分read/write**: `read(max)` は1〜`max` バイトを返し、`write(bytes)` は0〜長さのバイトを書く。呼出し側が、終わるまで反復する。
- **EOFと失敗の区別**: `read` の `Ok(None)` は EOF(正常な終わり。EOF の後も `None` を返し続ける)。`Err(IoError)` は失敗。`UnexpectedEof` は、決まった長さを読むはずが足りなかったときの失敗で、EOF そのものではない。
- **保留した失敗**: 生の read が「バイトを得た後で失敗した」とき、得たバイトを先に返し、失敗は次の呼出しで返す。バイトを捨てない。
- **進捗0**: 長さが正の入力に `write` が0を返すと、反復は永久に終わらない。`write_all` は、最初の1回で `Err(WriteZero)` にする。
- **close の2回目**は `Err(Closed)`。`defer` の本体では `try` を使えないので、失敗を捨てることを名前で示す `close_quietly` を使う。

根拠: ADR 0056 決定3〜6、設計書8・9節、ADR 0026(インターフェース)、暫定判断は ADR 0064。

## 小さい入力例
```sh
ruby -Ilib bin/luma run examples/io_contract.lm
```
```
ok calls=3 bytes=5            # 1回に2バイトだけ書ける writer で、"hello" を3回の write で書き切る
WriteZero calls=1 bytes=0     # 進捗0の writer。最初の1回で Err(WriteZero)。無限反復しない
read 2 bytes                  # 1回に1バイトずつ返す reader を、EOF まで読み切る
closed again: Err(Closed)     # close_quietly の後の close は2回目
```
意図的な失敗例: `def f(r: Reader): Int` は `LUMA-T067`(インターフェース名は型として使えない)。`impl Closer for S` で `close` を書かないと `LUMA-T064`、署名が違うと `LUMA-T065`。

## 理論はどのコードに対応するか
| 理論 | 実装 |
|---|---|
| 契約の宣言 | `stdlib/io.lm` の `interface Reader`・`Writer`・`Closer` |
| 部分read・保留の失敗 | `stdlib/memio.lm` の `MemReader`(`chunk` で粒度、`fail_at` で保留の失敗) |
| 部分write・進捗0 | `MemWriter`(`room` が1回の上限。0 なら進捗0) |
| 反復と進捗0の検出 | `Std::Mem.write_all`(`n <= 0` で `WriteZero`)、`Std::Mem.read_all` |
| 失敗を捨てる | `Std::Mem.close_quietly` |
| 契約テスト | `test/io_contract_programs.rb`(ケース表)、`test/unit/io_contract_m7_test.rb` |

## 契約テストの方式
インターフェースを型として使えない(T067)ので、`check(r: Reader)` のような共通関数は書けない。代わりに、ケース表(データ、失敗位置、期待)を具体型名 `%T` を置き換えたプログラムへ展開し、型ごとに実行する。ケース表は、1回の粒度に依らない契約(連結した内容、EOF、失敗の位置)だけを検査する。stdlib の型と、テスト内の独立した実装の両方に同じ表を適用する。参照評価器とVMの出力が一致することも検査する。

## 実装の制約と次に発展させる点
- `write_all`・`read_all`・`close_quietly` は `MemWriter`/`MemReader` 専用。型パラメータ制約(#36)が入ると、任意の `Writer` を受ける `Std::IO.write_all`、`copy`、`BufReader[R]` に一般化できる。
- `File` とHostのfd操作、Hostの失敗コードから `IoKind` への対応は未対応(Host ABIの決定後)。
- 閉じた後の `read`・`write` の動作は未決(ADR 0064 暫定判断5)。
