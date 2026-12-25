# SH0: 世代と固定点、決定的な出力

## 解決する問題と理論用語
コンパイラを自分の言語で書く(セルフホスト)ときは、「正しいコンパイラが、自分のソースをコンパイルして得た結果が、再び同じになるか」を確かめたい。

- **ブートストラップ**: 既にあるコンパイラ(C0、Ruby製)で、新しいコンパイラ(Luma製)の最初の版を作ること。
- **世代**: C0 がLuma製コンパイラのソースを訳したものが C1。C1 が同じソースを訳したものが C2、C2 が訳したものが C3。
- **固定点**: C2 と C3 がバイト列として一致すること。これは「コンパイラが自分自身を再現できる」という自己整合の証拠で、**正しさの証明ではない**(C0とC1が同じ観察結果を出すという適合性を別に検査する)。
- **決定的な出力**: 同じ入力から、いつ・どこで作っても同じバイト列になること。これが無いと、C2とC3のバイト比較が、中身が同じでも失敗する(または偶然成功する)。

## 小さい入力例と変換前後
同じソースを、別の場所に置いてコンパイルする。

```sh
mkdir -p /tmp/a /tmp/b/deep && printf 'def main: Int\n  1\nend\n' | tee /tmp/a/p.lm > /tmp/b/deep/p.lm
ruby -Ilib bin/luma build /tmp/a/p.lm -o /tmp/a.lbc
(cd /tmp/b/deep && ruby -I$OLDPWD/lib $OLDPWD/bin/luma build p.lm -o /tmp/b.lbc)
cmp /tmp/a.lbc /tmp/b.lbc && echo identical
```

変更前は、`.lbc` に入る `source.path` が `/tmp/a/p.lm` と `p.lm` で違い、`cmp` が失敗した。今は、どちらも `"path": "p.lm"`(入口のあるディレクトリ=プロジェクトrootからの相対パス)で一致する。

## 対応するクラス・メソッド
| 理論 | 実装 |
|---|---|
| 決定的な出力 | `Luma::Bytecode::Serializer.dump`(キー順固定のJSON、末尾LF1つ)、`CLI::LbcCommands#project_relative`(相対パス化) |
| 関数表の順序 | `Luma::Loader` の展開順がそのまま `functions` の順序になる(ADR 0024) |
| 実行にコンパイラが要らない | `lib/luma.rb` の `autoload`。`exec` は VM・Verifier・Serializer・Host・Heap だけを読む |
| 世代の手順 | `bootstrap/README.md`、進み具合は `docs/selfhost/status.md` |

## 実行コマンドと期待結果
```sh
ruby -Ilib bin/luma build examples/arithmetic.lm -o /tmp/x.lbc
ruby --disable-gems -Ilib bin/luma exec /tmp/x.lbc          # 7
ruby --disable-gems -Ilib -e 'require "luma"; Luma::CLI.new(["exec", "/tmp/x.lbc"]).run
  puts $LOADED_FEATURES.grep(/luma\/(lexer|parser|compiler|type_checker)/).inspect'   # 7 のあと []
```
意図的な失敗例: `lib/luma.rb` の autoload を `require_relative "luma/compiler"` に戻すと、`test/integration/sh0_base_cli_test.rb` の `test_exec_does_not_load_compiler_parts` が失敗する。`.lbc` に `Time.now` などを入れると、2回のbuildの比較が失敗する。

## 実装の制約と、次に発展させる点
- C1〜C3 はまだ存在しない(`compiler/main.lm` が無い)。手順は `bootstrap/README.md` に「未実装」と書いてある。次は SH1(標準ライブラリのLuma化)、SH2(Lexer・Parser)。
- ホストのRuby版・OSが変わったときの一致は、環境が1つなので未検査。
- 固定点の検査をCIに入れるかは、SH3が動いて実行時間を計測してから決める。
