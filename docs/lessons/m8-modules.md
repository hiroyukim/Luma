# M8: module と require をMIRまで運ぶ(ADR 0047、暫定)

## 解決する問題
複数ファイル・複数moduleのプログラムを、AST経路と同じ結果で、HIR・MIR・最適化・VMまで通す。理論用語では「名前空間の平坦化(name flattening)」と「ソース位置(provenance)の保持」。

## 小さい入力例と変換前後
`examples/requires/main.lm` は `require "lib/shapes"` と `require "lib/util"` を持つ。

1. Loader: `require` を、依存先の項目(定義)へ置き換える(`Loader#load`)。
2. Resolver: `module Util` の `def twice` を、トップレベルの `Util::twice` へ変える(`Resolver#resolve`)。
3. HIR: 関数表は平らで、関数名に `::` が含まれるだけ。`HIR::Lowering` はmoduleを知らない。

```sh
ruby -Ilib bin/luma hir examples/requires/main.lm
```

期待結果(抜粋)。`lib/util.lm`(ファイル番号1以上)の式には `#<ファイル番号>` が付き、入口のspanは付かない。

```
function Util::twice#s0(x#s3: Int) -> Int(t0)
    ...
    binary add : Int(t0) #2[41,46)
function main#s2() -> Int(t0)
    block : Int(t0) [172,220)
```

## 理論とコードの対応
| 理論 | クラス・メソッド |
|---|---|
| 静的読込み・循環検出 | `Luma::Loader#load` |
| 名前の平坦化 | `Luma::Resolver#resolve` |
| 位置の保持 | `Luma::Span#source_id`、`HIR::Printer#span_text` |
| 差分テスト | `test/integration/ir_module_cli_m8_test.rb` |

## 実行と確認
```sh
ruby -Ilib bin/luma run examples/requires/main.lm                 # 32
ruby -Ilib bin/luma run --via mir examples/requires/main.lm      # 32
ruby -Ilib bin/luma run --via opt-interp examples/requires/main.lm
```
`--via` のどの経路でも、値・trap・終了コードはAST経路と同じ。

## 意図的な失敗例
```sh
ruby -Ilib bin/luma run --via mir examples/lines/main.lm
```
`stdlib/io.lm:30:13: error[LUMA-H001]: type Bytes is not supported by the HIR/MIR pipeline yet ...`(`puts` の `bytes = to_bytes(...)`。ADR 0071 以前は `stdlib/fs.lm` の `host_read_text` の呼出し)。Std::IO/FSはHostを使うので、MIR経路は未対応(AST経路は動く)。診断は、ライブラリのファイルを指す。

## 制約と発展
- 読み込んだ関数は、使われなくてもすべて下げる。`require "std/io"` だけでH001になる。
- Host呼出しのMIR命令、到達可能な関数だけを下げる最適化は、次の課題(別ADR)。
