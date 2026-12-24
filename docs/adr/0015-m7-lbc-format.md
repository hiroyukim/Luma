# ADR 0015: M7の `.lbc`(JSONバイトコード)形式の暫定選択(Issue #24)

日付: 2026-12-24 / 状態: 承認済み(2026-12-24、luma-cycleの条件に基づく承認: テスト・RuboCop・CIが通り、固定ワークロードの比が基準 e87ce1a に対し1.17/1.5以下)。設計書5節末尾・10節・12節M7で決まっていない細部だけを置く。

## 仕様が定めていること(推測なし)
- 形式はJSON。任意精度整数は10進文字列。`format_version` 必須。非互換バージョンは拒否。Ruby Marshalを配布形式にしない。
- コマンド: `luma build source.lm -o program.lbc` / `luma exec program.lbc` / `luma disasm program.lbc`。終了コードは成功0、trap 1、コンパイル・CLI不正2。
- 読込み後は必ずVerifierを通す(Issue #24)。JSONは標準ライブラリ `json` のみ。

## 暫定決定
- **文書の形**: `{format: "luma-bytecode", format_version: 1, top_locals, constants, structs, functions, instructions, source?}`。`format` は識別用の固定文字列(無い・違う場合は拒否)。
- **定数**: `{type: "int", value: "123"}`(10進文字列。先頭ゼロ・`+`・空は不正)、`{type: "bool", value: true}`、`{type: "unit"}`、`{type: "string", value: "..."}`。Bytes定数は、現行VerifierがBytes定数を拒否するので形式に含めない。
- **命令**: `{op: "CONST", operand: 0, span: {source_id, start_byte, end_byte} | null}`。operandは null・整数・整数2個の配列(CALLとGET_FIELD)。`span` キーは必須(値はnull可)。opcode名は `[A-Z_]` の形だけ受理し、未知のopcodeはVerifier(LUMA-V0xx)が拒否する。
- **型名**: 関数表・構造体表の型は文字列(`Int`、`User` など)。識別子の形だけを検査し、既知の型かはVerifierに任せる。
- **ソースの埋込み**: 任意の `source: {path, text}`。`build` は常に埋め込み、`exec` が `run` と同じ位置付き診断(例 `p.lm:2:3: error[LUMA-R001]`)を出せるようにする。無い場合は位置なしの `error[CODE]: message` を出す。Spanは元ソースのバイト位置のまま。
- **診断code**(形式の不正。primary_spanなし): `LUMA-B001` JSONとして不正(構文・UTF-8・入れ子の深さ上限16)、`LUMA-B002` 最上位や `format`・`format_version` が不正・欠落、`LUMA-B003` 非互換の `format_version`(現行は1のみ。将来版も旧版も拒否。移行規則は未決)、`LUMA-B004` セクションの形の不正。意味の不正はVerifierの `LUMA-V0xx`。
- **API**: `Luma::Bytecode::Serializer.dump(program, source:)` / `.load(text)`(Verifier検査済み)/ `.decode(text)`(Verifier前。CLIが埋込みソースで診断に位置を付けるため)。`Luma::Bytecode::Disassembler`。出力は決定的(`JSON.pretty_generate`)。
- **`exec` のオプション**: `run` と同じ `--trace` `--gc-stress` `--gc-stats` を受ける(実行部を共有するだけで新機能ではない)。
- **disasm**: 表(定数・構造体・関数)と、関数の見出し付き命令列を出す。出力の細部は教材用で、安定した機械可読形式ではない。

## 未決・制約
- 将来のバージョン互換(前方・後方の読込み規則)は決めていない。
- `.lbc` は信頼できない入力として扱う(形の検査+Verifier)が、`source.text` と命令のSpanの整合は検査しない(診断の位置が不正確になるだけで、実行の安全性には影響しない)。
- 署名・圧縮・サイズ上限は範囲外。
