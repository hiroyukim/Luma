# M7: JSONバイトコード `.lbc`

## 解決する問題と理論用語
コンパイル結果(バイトコード)をファイルに保存し、後で実行したい。**直列化(シリアライズ)** は内部のデータ構造を、別の場所で復元できる文字列にする操作。復元した入力は信頼できないので、**実行前に必ずVerifierで検証**する(M3の検証と同じ規則)。Rubyの `Marshal` は、読込み時に任意のオブジェクトを作れるため、配布形式にしない。根拠は設計書5節末尾・10節、決めた細部は ADR 0015。

## 小さい入力例と変換前後
```sh
echo '1 + 2' > a.lm
ruby -Ilib bin/luma build a.lm -o a.lbc      # コンパイルして保存(stdoutは空、終了コード0)
ruby -Ilib bin/luma exec a.lbc               # 3
ruby -Ilib bin/luma disasm a.lbc             # 逆アセンブル
```
`.lbc` の抜粋(任意精度整数は**10進文字列**。JSONの数値は実装によってdoubleに丸められるため):
```json
{ "format": "luma-bytecode", "format_version": 1,
  "constants": [ { "type": "int", "value": "123456789012345678901234567890" } ],
  "instructions": [ { "op": "CONST", "operand": 0, "span": { "source_id": 0, "start_byte": 0, "end_byte": 30 } } ] }
```

## 理論と実装の対応
| 概念 | 実装 |
|---|---|
| 書出し | `Luma::Bytecode::Serializer.dump`、部品は `Serializer::Encoder` |
| 読込み(形の検査) | `Serializer.decode`、`Serializer::Decoder`(診断 `LUMA-B001`〜`B004`) |
| 読込み後の検証 | `Serializer.load` = decode + `Bytecode::Verifier`(`LUMA-V0xx`) |
| 逆アセンブル | `Luma::Bytecode::Disassembler` |
| CLI | `lib/luma/cli/lbc_commands.rb`(build / exec / disasm) |

2段階の拒否に注意する。**形**(JSONか、`format_version` はあるか、各項目の型は正しいか)は `LUMA-B***`、**意味**(オペランドの範囲、スタックの高さ、型、ローカル初期化)は `LUMA-V***`。

## 意図的な失敗例
```sh
echo garbage > bad.lbc && ruby -Ilib bin/luma exec bad.lbc     # error[LUMA-B001] ... 終了コード2
# format_version を 2 に書き換え                                  # error[LUMA-B003] unsupported format_version 2
# CONST の operand を 99 に書き換え                                # bad.lm:1:1: error[LUMA-V002] ...(Verifierが拒否。実行されない)
```
`exec` の結果は `run` と同じ(値・trap・終了コード0/1/2)。`.lbc` はソース本文を埋め込むので、trapの位置も `run` と同じ形で出る。

## 実装の制約と発展
- バージョンは1だけ。互換規則(旧版の読込み)は未定。
- Bytes定数は形式に無い(現行のVerifierが定数としては認めない)。
- 発展: 最適化後のバイトコード、モジュール単位の `.lbc`、署名・サイズ上限。
