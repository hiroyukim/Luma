# Std::Text の拡張: スカラー値単位の操作・split/join・ASCII の文字種判定(Issue #93、ADR 0131)

## 解決する問題と理論用語
エディタのような利用者プログラムは、「3文字目から2文字」「`w` で次の単語へ」を、UTF-8 の `String` に対して書く。ここで**バイト位置**(Span・`Bytes` の添字)と**スカラー値の位置**(利用者に見える文字の数)を混ぜると、多バイトの文字の途中を指してしまう。`Std::Text` の新しい関数は、位置・長さを常にスカラー値の数で受け、バイト位置が要るときだけ `byte_offset_of` で変換する。文字種判定は ASCII だけ(Unicode の分類は範囲外)。ADR 0131 は、範囲外を `None` にする、`split` の空要素の規則、`is_word` の範囲を暫定で選んだ。

## 小さい入力例
```
require "std/io"
require "std/text"

def main: Unit
  s = "aé世😀z"
  case Std::Text.substring(s, 1, 3)
  in Some(t)
    puts(t)                                   # => é世😀
  in None
    puts("out of range")
  end
  puts("#{Std::Text.scalar_count(s)}")        # => 5(バイト数は 11)
  puts(Std::Text.join(Std::Text.split("a,b,,c", ","), "|"))   # => a|b||c
end
```

## 対応表
| 関数 | 範囲・規則 | 結果 |
|---|---|---|
| `scalar_count(s)` | | スカラー値の個数(`Int`) |
| `byte_offset_of(s, i)` | `0 <= i <= scalar_count`(`==` は全体のバイト長) | `Some(バイト位置)`、範囲外は `None` |
| `substring(s, start, len)` | `0 <= start`、`0 <= len`、`start + len <= scalar_count` | `Some(String)`、範囲外は `None` |
| `char_at(s, i)`・`scalar_at(s, i)` | `0 <= i < scalar_count` | 1文字の `String`・スカラー値の `Int`(`Option`) |
| `split(s, sep)` | 空要素を保つ。空の `sep` はスカラー値ごと | `Array[String]` |
| `join(parts, sep)` | 空配列は `""` | `String` |
| `is_space`・`is_digit`・`is_alpha`・`is_alnum`・`is_word`(スカラー値の `Int`) | ASCII だけ。`is_word` は英数字と `_` | `Bool` |
| `scalar_count_bytes(b)`・`byte_offset_of_bytes(b, i)` | 不正な UTF-8 は `None` | `Option[Int]` |

実装は `stdlib/text.lm`。`decode_scalar` で先頭から数え、切り出しは `bytes_slice`、`String` への復元は `string_from_utf8`。`split` の照合は `Std::Bytes.match_at`。

## 実行コマンドと期待結果
```sh
bundle exec ruby -Ilib:test test/unit/std_text_ext_test.rb   # 参照評価器とVMが一致。C0 の列との差分も検査
```
差分テスト: `byte_offset_of(s, i)` を `line_column` に渡した列が、C0 の `SourceFile#location` の列と一致する(固定seed)。

## 意図的な失敗
範囲外は trap ではなく `None`。`substring("abc", 1, 3)` は `None`(`start + len` が3を超える)。`Bytes` の不正な列は `None`。

```
Std::Text.scalar_count_bytes(bytes [97, 128])   # => None(孤立した継続バイト)
Std::Text.is_alpha(233)                          # => false(é は ASCII ではない)
```
MIR で動かすと、`Bytes` を使うので止まる。
```
$ luma ir prog.lm
std/io.lm:30:13: error[LUMA-H001]: type Bytes is not supported by the HIR/MIR pipeline yet ...
```

## 実装の制約と発展
- `substring`・`byte_offset_of` は先頭から数えるので O(n)。ループで繰り返すと O(n^2)。
- 結合文字・全角幅・Unicode の分類・正規化は未対応。正規表現は R1。
- 発展: `Bytes` 版の統一、位置の索引(行頭のバイト位置の表)、`Eq` 相当のインターフェース後の汎用化。
