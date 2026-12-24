# M7: require の静的読込みと循環拒否

## 解決する問題と理論用語
プログラムが大きくなると、定義を複数のファイルに分けたくなる。`require "path"` は、別のファイルの定義を**コンパイル時に**取り込む(**静的読込み**、static linking at compile time)。実行時に探す動的読込み(RubyのrequireやLoad)とは違い、プログラムを実行する前に、必要なファイルが全部そろい、依存関係が決まる。ファイルどうしの依存は有向グラフになり、**循環**(a が b を、b が a を要求する)があると読み込む順序が決まらないので、初版は拒否する(設計書12節)。根拠は設計書3.6節・9節・12節、決めた細部は ADR 0024(暫定)。

## 小さい入力例と変換前後
`examples/requires/` の3ファイル。
```ruby
# main.lm(入口)
require "lib/shapes"
require "lib/util"
def main: Int
  Util::twice(Shapes::area(3, 4)) + Util::twice(3)
end
```
```ruby
# lib/shapes.lm                     # lib/util.lm
require "lib/util"                  module Util
module Shapes                         def twice(x: Int): Int
  def area(w: Int, h: Int): Int         x + x
    Util::twice(w * h) / 2 + 1        end
  end                               end
end
```
Loaderは入口から深さ優先で読み、`require` の位置に依存先の定義を並べる。結果は(`util` は1回だけ)`module Util` → `module Shapes` → `def main` の1つのProgramで、`require` は残らない。以降の工程(名前解決・型検査・VM)は複数ファイルを知らず、#19の `Resolver` が `Shapes::area` などを通常どおり解決する。値は `area(3,4) = 24/2+1 = 13`、`twice(13) + twice(3) = 26 + 6 = 32`。

## 理論がどのクラス・メソッド・データ構造に対応するか
| 理論 | 実装 |
|---|---|
| 字句・構文 | `Lexer::KEYWORDS` の `require`、`Parser::Modules#parse_require`、`AST::Require(path, path_span, span)` |
| 探索規則 | `Loader#locate`: パスの形(小文字の区間を `/` でつなぐ)を検査し、`std/` なら標準ライブラリroot、他はプロジェクトroot(入口のディレクトリ)だけから探す |
| 依存グラフの走査 | `Loader#load_library`/`#expand`: 深さ優先。`@loaded`(読込み済みの集合)で菱形の依存を1回にする |
| 循環検出 | `Loader#reject_cycle`: 読込み中のファイルの列 `@stack` に、これから読むファイルがあるか(T050) |
| 定義だけ許す | `Loader#reject_actions`: ライブラリのトップレベルに式文があればT051。実行しない |
| ファイル入出力 | 注入された `Host::FileSystem#read` だけ。Rubyのrequireは使わない |
| 複数ファイルの位置 | `SourceFile#id` と `Span#source_id`。`Loader::Result#sources` が引く表、CLIの `source_for` が診断のファイルを選ぶ |

## 実行コマンド、期待結果、意図的な失敗例
```sh
ruby -Ilib bin/luma run examples/requires/main.lm      # 32
ruby -Ilib bin/luma ast examples/requires/main.lm      # Require("lib/shapes") が見える(入口だけを解析)
ruby -Ilib bin/luma build examples/requires/main.lm -o /tmp/r.lbc && ruby -Ilib bin/luma exec /tmp/r.lbc   # 32
```
意図的な失敗(いずれも終了コード2、診断はstderr):
- `require "../secret"` / `require "/etc/passwd"` / `require "Util"` → `error[LUMA-T048]`(Spanはパスのリテラル。ファイルは読まない)
- `require "std/io"`(`stdlib/` がまだ無い) / `require "nope"` → `error[LUMA-T049]`
- a.lm が `require "b"`、b.lm が `require "a"` → `b.lm:2:1: error[LUMA-T050]: require cycle: a -> b -> a`
- ライブラリに `puts(1)` や `1 / 0` を書く → `error[LUMA-T051]`(`1 / 0` も実行されず、読込みの診断になる)
- `luma run` でライブラリ内のtrap(0除算)は、`z.lm:3:5: error[LUMA-R001]` のようにそのファイルの位置で、終了コード1。

## 実装の制約と、次に発展させる点
- 標準ライブラリ本体(`stdlib/`)は未作成。`std/io` は現状T049になる(テストは標準ライブラリrootを注入して検査する)。
- ファイル名とmodule名の対応は強制しない。入れ子の名前空間(`Std::IO`)・別名・条件付き読込みは未決(ADR 0024)。
- パス脱出は、パスの形の制限で防ぐ。シンボリックリンクは解決しない。
- 複数ファイルの `.lbc` にはソース本文を埋め込まないので、`exec` のtrapは位置なしで報告する。
- 発展: 標準ライブラリ(Std::IO)の実装、複数ファイルを持つ `.lbc` のソース表、増分コンパイル。
