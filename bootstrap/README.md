# bootstrap/: C0 → C1 → C2 → C3 の手順

根拠: `docs/spec/self_hosting.md` 2節(世代)・3節(決定的な出力)・7節・8節、ADR 0065・0068。
この文書の「実行できる」と書いた手順だけが、現在のリポジトリで動く。「未実装」の段階のコマンドは、将来の形を示すだけで、実行すると失敗する。

| 名前 | 意味 | 状態 |
|---|---|---|
| C0 | Ruby製コンパイラ(`lib/luma/`、基準実装) | あり |
| C1 | C0が `compiler/main.lm` をコンパイルした `.lbc` | 入口だけ実装(Issue #62。`tokens|ast` は未対応と表示して非0。Lexer・Parser は未実装) |
| C2 | C1が `compiler/main.lm` から生成した `.lbc` | 未実装 |
| C3 | C2が同じソースから生成した `.lbc` | 未実装 |

固定点の条件は「C2 と C3 がバイト列として一致する」。一致は再現性とコード生成の自己整合の証拠にすぎず、正しさの証明ではない。
適合性(同じ入力でC0とC1が同じ観察結果を出す)も別に検査する(8節)。`.lbc` の種はコミットしない。

## C0(実行できる)

C0は `luma build` で `.lbc` を作る。出力は決定的なので、同じ入力から2回作ると、バイト列が一致する。

```sh
ruby -Ilib bin/luma build examples/arithmetic.lm -o /tmp/c0_a.lbc
ruby -Ilib bin/luma build examples/arithmetic.lm -o /tmp/c0_b.lbc
cmp /tmp/c0_a.lbc /tmp/c0_b.lbc && echo identical   # 期待: identical(終了コード0)
ruby --disable-gems -Ilib bin/luma exec /tmp/c0_a.lbc   # 期待: 7
```

- 入力: Lumaのソース(入口のあるディレクトリがプロジェクトroot)。出力: JSON形式の `.lbc`。
- 決定性の規則: キーの順序は固定、時刻・PID・乱数・絶対パスを入れない(ソースの識別はプロジェクトroot相対パス)、関数表はLoaderの展開順、末尾はLF1つ。配置先のディレクトリや作業ディレクトリが違っても同じバイト列になる。
- `luma exec` は、Ruby製のコンパイラ部品(Lexer・Parser・Resolver・型検査・Compiler)を読み込まない(`test/integration/sh0_base_cli_test.rb` が別プロセスで `$LOADED_FEATURES` を検査する)。

## C1(入口だけ。コンパイルはできない)

入力: `compiler/main.lm`(入口と Source・Span・診断だけ。Lexer 以降は未実装で、SH2 の後続Issueと SH3 で作る)。コンパイルは未実装なので、C2・C3 は作れない。

```sh
ruby -Ilib bin/luma build compiler/main.lm -o bootstrap/out/c1.lbc
ruby -Ilib bin/luma exec bootstrap/out/c1.lbc -- tokens examples/arithmetic.lm   # 期待: 未対応と表示、終了コード1
```

期待する出力: `bootstrap/out/c1.lbc`(C0が作る。コミットしない)。

## C2(未実装)

C1(Ruby製VM上で実行)に、同じ `compiler/main.lm` をコンパイルさせる。`exec` の引数は `--` の後ろ(ADR 0067)。

```sh
# 未実装: C1 が存在しない。入出力のパスの渡し方(host_args)は SH3 で決める。
ruby -Ilib bin/luma exec bootstrap/out/c1.lbc -- compiler/main.lm bootstrap/out/c2.lbc
```

期待する出力: `bootstrap/out/c2.lbc`。C1とC2の一致は要求しない(一致したら記録し、しなければ差の理由を記録する)。

## C3(未実装)と固定点の検査

```sh
# 未実装: C2 が存在しない。
ruby -Ilib bin/luma exec bootstrap/out/c2.lbc -- compiler/main.lm bootstrap/out/c3.lbc
cmp bootstrap/out/c2.lbc bootstrap/out/c3.lbc   # 期待: 一致(固定点)
```

固定点の検査をCIに入れるかは、SH3が動いて実行時間を計測してから決める(ADR 0065)。それまでCIに入れない。

## 進み具合

C0の機能ごとの移植状況は `docs/selfhost/status.md`。
