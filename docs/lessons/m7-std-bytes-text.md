# M7: Std::Bytes と Std::Text(バイトと文字、Spanと列、連結の費用)

## 解く問題と理論用語
`Bytes` は不変のバイト列、`String` は不変のUTF-8文字列で、別の型。UTF-8では1つのUnicodeスカラー値が1〜4バイトになる。コンパイラが扱う位置は2種類ある。

- **Span**: UTF-8の**バイト位置**の半開区間 `[開始, 終了)`。計算が単純で、切り出しが速い。
- **表示の位置**: **1始まりの行**と、**Unicodeスカラー値単位の1始まりの列**。人が読む診断に使う。

同じ位置でも数が違う。`"aあ"` で「あ」の次は、バイト位置4、列3。`Std::Text.line_column` がこの変換で、`Luma::SourceFile#location`(Ruby製のC0)と同じ規則をLumaで書き直したもの。

## 小さい入力と変換
`examples/text.lm`(`"aあ\nい"` = a(1) あ(3) LF(1) い(3) = 8バイト)。

```
$ ruby -Ilib bin/luma run examples/text.lm
0 -> 1:1
2 -> none        # 「あ」の途中。文字の境界でないので定義しない
5 -> 2:1         # LFの次は2行目の先頭
8 -> 2:2         # 終端(半開区間)。「い」の次
99 -> none       # 範囲外
8 bytes
```

## 理論はどのコードに対応するか
- `stdlib/bytes.lm`: `Std::Bytes.get/slice/concat/from_array/length` は組込み5つの薄い包み。`equals`・`starts_with`・`index_of` は `==` が `Bytes` に使えないので、ループで1バイトずつ比べる(組込みにしない。ADR 0057)。
- `stdlib/text.lm`: `decode_scalar` は先頭バイトで幅を決め(`0xxxxxxx`=1、`110xxxxx`=2、`1110xxxx`=3、`11110xxx`=4)、継続バイト(`10xxxxxx`)を畳み込んで値にする。**過長な符号**(`C0 AF` など。同じ文字の長い表現)、**サロゲート**(`ED A0 80`〜)、**U+10FFFF超**(`F4 90`〜)は不正として `None`。`line_column` は先頭から1スカラー値ずつ進め、LF で行を増やして列を1に戻す。`parse_int` は桁を `value * 10 + digit` で畳み込む(`Int` は任意精度なので桁あふれしない)。

## 連結の費用
`Bytes` は不変なので、`Std::Bytes.concat` は毎回コピー(O(n))で、ループで繰り返すと O(n²)。多数の部分を組み立てるときは `Array[Int]` に `push` で貯め、`Std::Bytes.from_array` で一度に作る。

## 実行と意図的な失敗
```
ruby -Ilib bin/luma run examples/text.lm
ruby -Ilib bin/luma run <(printf 'require "std/bytes"\ndef main: Int\n  Std::Bytes.get(to_bytes("a"), 1)\nend\n')   # LUMA-R006、終了コード1
```
`decode_scalar` の失敗(不正なUTF-8)はtrapでなく `None`(予期できる外部入力の失敗)。範囲外の添字はプログラムの誤りなのでtrap。

## 制約と発展
- MIR(`luma ir`)は H001。`line_column` は呼出しごとに先頭から数えるので、行頭の索引を持つ版は性能が問題になったとき。
- `String` の比較・整列・部分列、`Reader`/`Writer` は別の決定(ADR 0057・0056)。
