# 教材: ネイティブバックエンド N1-0 — 式から機械語、最小の ELF まで

関連: Issue #108、[ADR 0121](../adr/0121-native-backend-proposal.md)(案と決定)、[ADR 0122](../adr/0122-native-n1-0-runtime-choices.md)(暫定)。実装: `lib/luma/native/`(`assembler.rb`・`elf.rb`・`codegen.rb`・`compiler.rb`・`listing.rb`)、`lib/luma/cli/native_commands.rb`。

## 1. 解決する問題と用語
Ruby 製 VM は、バイトコードを1命令ずつ解釈する。**ネイティブコード生成**は、プログラムを CPU が直接実行する機械語にして、Ruby を使わずに動かす。ここでは外部のアセンブラ・リンカ・libc・LLVM・FFI を使わず、**命令エンコーダ**(命令 → バイト列)と **ELF 書出し**(バイト列 → 実行ファイル)を自分で書く。速くなるかは**未計測**で、この教材は速度を主張しない。

- 入力は、型検査と MIR の検証を通った、最適化前の MIR(`luma ir` の表示)。
- 値はすべて関数のスタックフレームのスロットに置く(レジスタ割当てはしない)。単純で、VM との差分の原因を切り分けやすい。

## 2. 最小の ELF(132 バイト)
`exit(42)` だけをする機械語 12 バイト(`mov edi, 42` = `bf 2a 00 00 00`、`mov eax, 60` = `b8 3c 00 00 00`、`syscall` = `0f 05`)に、ELF ヘッダ 64 バイトとプログラムヘッダ 56 バイトを付けると 132 バイトになる(`test/native_elf_test.rb`)。

| フィールド | オフセット | 大きさ | 値 | 意味 |
|---|---|---|---|---|
| `e_ident` | 0 | 16 | `7f 45 4c 46 02 01 01 00...` | `\x7fELF`、64ビット、小エンディアン、版1 |
| `e_type` | 16 | 2 | 2 | ET_EXEC(静的な実行ファイル) |
| `e_machine` | 18 | 2 | 62 | x86-64 |
| `e_version` | 20 | 4 | 1 | |
| `e_entry` | 24 | 8 | 0x400078 | 実行開始のアドレス(読み込み先 + 120) |
| `e_phoff` | 32 | 8 | 64 | プログラムヘッダの位置 |
| `e_shoff` | 40 | 8 | 0 | セクションヘッダは無い |
| `e_flags` | 48 | 4 | 0 | |
| `e_ehsize` / `e_phentsize` | 52 / 54 | 2 / 2 | 64 / 56 | ヘッダの大きさ |
| `e_phnum` | 56 | 2 | 1 | プログラムヘッダは1個 |
| `e_shentsize` / `e_shnum` / `e_shstrndx` | 58 / 60 / 62 | 2 / 2 / 2 | 64 / 0 / 0 | |
| `p_type` | 64 | 4 | 1 | PT_LOAD(メモリへ読み込む) |
| `p_flags` | 68 | 4 | 5 | R+X。書込み可にしない(ADR 0122 未決10) |
| `p_offset` | 72 | 8 | 0 | ファイルの先頭から写す |
| `p_vaddr` / `p_paddr` | 80 / 88 | 8 / 8 | 0x400000 | 読み込み先 |
| `p_filesz` / `p_memsz` | 96 / 104 | 8 / 8 | 132 | ファイル全体の大きさ |
| `p_align` | 112 | 8 | 0x1000 | ページ境界 |
| (機械語) | 120 | 12 | | `e_entry` が指す |

この表は `Luma::Native::ELF.layout(code_size)` が返す表そのもの(バイト列はこの表から作る)。`readelf -h` で照合してもよいが、テストの前提ではない。

## 3. 式から機械語へ(`def main: Int; 6 * 7; end`)
1. `luma ir x.lm` で MIR を見る: `v0 = const 6`、`v1 = const 7`、`v2 = mul v0, v1`、`return v2`。
2. `luma native-asm x.lm` で、MIR 命令 → x86-64 命令 → バイト列を見る(抜粋。左端はファイル内のオフセット)。

```
; v0 = const 6 : Int
  00ff  b8 0c 00 00 00        mov eax, 12          ; Int は 2 倍して持つ(最下位ビット0)
  0104  48 89 45 f8           mov [rbp-8], rax     ; v0 のスロットへ
; v1 = const 7 : Int
  0108  b8 0e 00 00 00        mov eax, 14
  010d  48 89 45 f0           mov [rbp-16], rax
; v2 = mul v0, v1 : Int
  0111  48 8b 45 f8           mov rax, [rbp-8]
  0115  48 8b 4d f0           mov rcx, [rbp-16]
  0119  48 c1 f8 01           sar rax, 1           ; 片方のタグを外す
  011d  48 0f af c1           imul rax, rcx        ; 12/2 * 14 = 84 = 42 * 2(タグ付き)
  0121  0f 80 0d 00 00 00     jo overflow          ; 63 ビットを超えたら「未対応」
```
3. 値の表現: Int は `n * 2`。足し算・引き算はタグ付きのまま `add`・`sub` でき、あふれ(63 ビット超)は CPU のあふれフラグ(`jo`)で分かる。最下位ビット1は、将来の多倍長整数(N1-3)のために空けてある。Bool は 0/1、Unit は 0。
4. 命令の符号化の例: `mov rax, rcx` = REX.W(`48`)+ オペコード `89` + ModRM(`c8`: 直接指定、reg=rcx、rm=rax)。`rbp` 相対のメモリは ModRM の mod=01 + 8 ビットの変位。`rsp` を基準にするときは SIB バイト `24` が要る。分岐は、次の命令の先頭からの相対 32 ビット(`jo overflow` の `0d 00 00 00` は、そこから 13 バイト先)。
5. 起動コード(`_start`)は、`r15 = 1`(呼出しの深さ。`main` が 1)にして `main` を呼び、戻り値(`rax`)を 10 進にして `write(1, ...)`、`exit_group(0)`。

## 4. 実行コマンドと期待結果
```sh
ruby --disable-gems -Ilib bin/luma native examples/arithmetic.lm -o /tmp/out   # 生成。終了コード0
/tmp/out; echo $?                                                              # 値と改行、続いて 0
ruby --disable-gems -Ilib bin/luma native-asm examples/arithmetic.lm          # 観察
```
- ゼロ除算・再帰の上限は、VM と同じ診断(stderr)と終了コード1。例: `7 / 0` → `x.lm:2:3: error[LUMA-R001]: division by zero (/)`。
- **意図的な失敗**: 文字列や配列を使うと `native: 未対応: MIR 命令 NewString`(終了コード2)。63 ビットを超える演算(`4611686018427387903 + 1`)は、実行時に `native: 未対応: Int overflow(63 ビットを超える値)`(終了コード2)。VM は任意精度で計算するので、ここは VM と一致しない(黙って誤値を出さないための「未対応」)。

## 5. 検証(テスト)
- `test/native_encoder_test.rb`: 命令ごとの機械語。`test/native_elf_test.rb`: ヘッダの各フィールドと 132 バイト。
- `test/native_cli_test.rb`: 6*7、決定性、`--disable-gems`、未対応、trap、あふれ、`native-asm`。
- `test/native_diff_test.rb`: 参照評価器・非最適化 VM・最適化 VM・ネイティブの stdout・stderr・終了コードの比較(固定 seed)と、ネイティブの演算をわざと間違える変異の検出。x86-64 Linux 以外では実行の検査を行わず、`環境非対応` と表示する(生成バイト列の検査は常に行う)。

## 6. 制約と次
- 範囲: Int/Bool/Unit・四則・比較・`if`・`while`・関数呼出し。文字列・配列・構造体(N1-1)、GC(N1-2)、多倍長(N1-3)は未対応。物理レジスタ割当て・最適化後の SSA からの生成・AArch64・JIT・Luma 版エンコーダ(E2)も範囲外。
- 巨大なフレームを深く重ねるとネイティブスタックを使い切りうる(測っていない。ADR 0122)。
- 速度は断言しない。測るなら `bench/run.rb` の作業負荷と比べる(N1-0 完成後)。
