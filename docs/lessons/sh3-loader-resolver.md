# 教材: SH3 の Loader・Resolver(module・require・`A::b`・決定的な展開順を Luma で書く、Issue #78、ADR 0102)

## 解決する問題と理論用語
#77 までの C1 は、1ファイルで、`module` も `require` も使えない入力だけを `build` できた。ところが C1 自身のソース(`compiler/*.lm`)は、約30ファイルを `require` でつなぎ、`module Luma::Cli` のようなモジュールの関数を `Luma::Cli.run(...)` と呼ぶ。この単位は、その2つを C1 に移す。

- **静的な読込み**(ADR 0024): `require "lib/util"` はコンパイル時に、書かれた位置へ依存先の定義を展開する(深さ優先)。実行時には何も読まない。
- **決定的な展開順**(spec 3節3): 複数ファイルの関数表の順序は、この展開順で決まる。同じファイルは1回だけ読む(菱形の依存は循環ではない)。読込み中のファイルの列にあるファイルを要求したら循環(`LUMA-T050`)。
- **名前の平坦化**(ADR 0023): モジュールの関数 `Geometry.square` を、トップレベルの関数 `Geometry::square` に直す。型検査・コード生成は、モジュールを知らない。
- **名前解決**: 修飾名 `A::b`・`A::B.c`(名前空間つき)を、モジュールの表で引く。未定義のモジュールは `LUMA-T046`、モジュールに無い関数は `LUMA-T047`。モジュールの中では、同じモジュールの関数が先に見つかる。仮引数は呼出しを隠す。
- **字句だけのパス処理**: C1 の Host には作業ディレクトリも絶対パスも無い。ファイルの同一性は、入口の指定とプロジェクトroot・標準ライブラリrootを、字句だけで正規化した文字列で判断する(ADR 0102)。

## 小さい入力例と変換前後
`examples/requires/main.lm`:
```
require "lib/shapes"
require "lib/util"
def main: Int
  Util::twice(Shapes::area(3, 4)) + Util::twice(3)
end
```
`lib/shapes.lm` は `require "lib/util"` と `module Shapes` を持つ。Loader は次の順に並べた1つの Program にする(依存先が先、`require` は残らない)。

```
[ module Util, module Shapes, def main ]            # Loader の出力(require は取り除かれた)
[ def Util::twice, def Shapes::area, def main ]     # Resolver の出力(モジュールを平らにし、呼出しを解決した)
```
`luma disasm` で見ると、関数表は `Util::twice`・`Shapes::area`・`main` の順になる。読み込んだファイルが2つ以上のときは、`.lbc` に `source`(本文)を埋め込まない(Span が1つの本文を指せないため。C0 と同じ)。

## どのクラス・メソッド・データ構造に対応するか
| 理論 | C1(`compiler/`) | C0(`lib/luma/`) |
|---|---|---|
| 読込み・展開・循環・重複 | `loader.lm` の `Luma::Loader.load`・`expand`・`load_library`・`reject_cycle` | `loader.rb` の `Loader#load`・`expand`・`load_library` |
| パスの検査(T048)・探索先 | `locate`・`valid_parts`・`valid_segment` | `Loader#locate` |
| ファイルの読込み(T049) | `read_source`(`Std::File`。SH1) | `Loader#read_source`(Host の `FileSystem`) |
| ライブラリのトップレベル(T051) | `reject_actions` | `Loader#reject_actions` |
| 字句だけの正規化 | `normalize`・`dirname`・`split_path` | `File.expand_path`・`File.dirname` |
| 名前の表(T005) | `resolver.lm` の `collect`・`collect_functions`(`RState`) | `Resolver#collect` |
| 呼出しの解決(T046・T047・短縮形 `puts`) | `resolve_call_name`・`resolve_qualified`・`prelude_alias` | `Resolver#resolve_call_name` ほか |
| 木の書換え | `rewrite`(`Result[Node, Diagnostic]`。ノードごとに新しい木を返す) | `Resolver#rewrite` |
| 診断を出すファイルの選択 | `Luma::Loader.source_for`(Span の `source_id` で引く) | `CLI#source_for` |
| `source` を埋め込まない | `Luma::Lbc.dump_with(embed: false)` | `Serializer.dump(source: nil)` |

状態(読んだファイルの一覧・読込み済みの集合・循環検出の列)は、Luma の構造体にフィールド書込みが無いので(ADR 0079)、変更できる `Array`・`Map` を `LoadState` に持たせて渡す。

## 実行コマンドと期待結果
```sh
ruby -Ilib bin/luma build examples/requires/main.lm -o /tmp/c0.lbc          # C0
ruby -Ilib bin/luma build compiler/main.lm -o c1.lbc                        # C1 を作る(手順は docs/selfhost/status.md)
ruby -Ilib bin/luma exec c1.lbc -- build examples/requires/main.lm -o /tmp/c1.lbc
cmp /tmp/c0.lbc /tmp/c1.lbc                                                 # 一致(作業ディレクトリが違っても同じ)
bundle exec ruby -Ilib:test test/integration/sh3_loader_diff_test.rb
bundle exec ruby -Ilib:test test/integration/sh3_loader_mutation_test.rb
```
標準ライブラリは、C1 を動かす作業ディレクトリの `stdlib/`(リポジトリのルートで動かす想定。ADR 0102)。`std/io`・`std/file` は、#79・#80・#86(Host 組込み `host_*`。docs/lessons/sh3-host-builtins.md)の後は、C1 が C0 とバイト一致でコンパイルできる。

## 意図的な失敗例
- `require "../x"`: `LUMA-T048`(パスの形)。`require "lib/missing"`: `LUMA-T049`。`a` と `b` が互いに `require`: `LUMA-T050`(`a -> b -> a`)。
- ライブラリに式 `1 + 2`: `LUMA-T051`。診断は、そのファイルの名前(`lib/u.lm`)で出る。
- `Nope::f()`: `LUMA-T046`。`M::zzz()`: `LUMA-T047`。同じ名前のモジュールを2回: `LUMA-T005`。
- `open_resource("x")`: 「未対応」(組込み関数 open_resource)。成功を装わない。#78 単独では `require "std/io"` が、interface・impl(#79 の前)、Host の組込み `host_write`(#86 の前)で止まっていた。

## 実装の制約と、次に発展させる点
- 標準ライブラリrootは `stdlib`(作業ディレクトリからの相対)に固定。C0 は「リポジトリの `stdlib/`」。ファイルの同一性は字句の正規化で、入口が `stdlib/` の中にあって絶対パスで指定されたとき、同じファイルを `std/...` でも読む入力は、C0 と判定が違いうる(ADR 0102)。シンボリックリンクは解決しない(C0 も同じ)。
- 読み込んだファイルの名前は `lib/u.lm`・`std/io.lm`(C0 も ADR 0102 で絶対パスをやめた)。入口は、指定したパスのまま。
- `open_resource`・`close_resource`(資源の組込み)を含むファイルは未対応(#86、ADR 0104)。`interface`・`impl`・ジェネリック関数は #79、`defer`・`do` は #80、`host_*` は #86 で範囲内。**C0→C1→C2→C3 の固定点はまだできない**(#82)。
- Resolver の T005・T046・T047 は、範囲外の構文(未対応)より後に報告される(ADR 0088 決定1と同じ扱い)。
- 次: ジェネリクス・interface/impl(#79)、Verifier の対応命令の拡張(#81)、固定点(#82)。
