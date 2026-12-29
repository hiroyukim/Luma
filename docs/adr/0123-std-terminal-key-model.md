# ADR 0123: Std::Terminal のキーの型と解析規則(Issue #96、暫定判断)

日付: 2026-12-29 / 状態: **承認済み**(2026-12-29。ユーザーが、本文の暫定判断(LF→Enter・BS→Backspace の畳み込み、不正入力は `Err(InvalidData)`、Alt+文字は `KeyUnknown`)のまま承認。覆せる。下の「ユーザーの確認が要る点」は、`luma-cycle` による自動承認の対象外としていた項目で、この承認で確認済み)。`docs/spec/` は編集しない。根拠: ADR 0107(端末の Host ABI。キー入力は `Bytes`、画面出力は `host_write` + ANSI、`host_poll` は ESC 単独の判別の足場)、ADR 0080(境界つき型パラメータ)、ADR 0064(Reader/Writer)、Issue #96。

## 決めたこと(暫定。後から覆せる)
1. **ファイルと名前**: `stdlib/terminal.lm`(`require "std/terminal"`)、モジュール `Std::Terminal`。Host の呼出しは増やさない。
2. **変種名は接頭辞 `Key`**: 列挙型の変種はプログラム全体で1つの名前空間(LUMA-T005)なので、`Key` の変種は `KeyChar(Int)`・`KeyEnter`・`KeyBackspace`・`KeyEsc`・`KeyUp`/`KeyDown`/`KeyRight`/`KeyLeft`・`KeyCtrl(Int)`・`KeyUnknown`、解析結果は `KeyParsed(Key, Int)`・`KeyIncomplete`・`KeyInvalid(Int)`。`ErrorKind` の `Invalid` と衝突させない。
3. **出力は `Bytes` を返す純粋関数**(`String` ではない。ADR 0107 の `host_write` の引数に合わせる)。行・列は1始まりで、1未満は1に丸める(CUP の 0 は 1 と同じ意味になるため、結果を一意にする)。移動量 `n <= 0` は空の `Bytes`(`CSI 0 A` は「1つ動く」になるので、何もしない意味では何も出さない)。
4. **キーの対応(xterm 系のみ)**: 0x20〜0x7E は `KeyChar`、多バイト UTF-8 は `KeyChar(スカラー値)`。CR(13)と LF(10)は `KeyEnter`、DEL(127)と BS(8)は `KeyBackspace`、1〜26 のうち上記を除くものは `KeyCtrl(c + 96)`(小文字の符号。Tab=9 は `KeyCtrl(105)`)。0 と 28〜31 は `KeyUnknown`。`ESC [ A〜D`(引数なし)と `ESC O A〜D` は矢印。他の CSI・SS3(Delete・F キー・修飾つき矢印)は、列の全幅を消費する `KeyUnknown`。`ESC` + 印字可能 ASCII(Alt+文字)は幅2の `KeyUnknown`。`ESC` + 制御バイトは、幅1の `KeyEsc`(次のキーは別に解析する)。
5. **不完全と不正の区別**: 有効な接頭辞で入力が尽きた(`ESC [ 1;`、`E3 81`)のは `KeyIncomplete`(続きを待つ)。続きが来ても有効になりえない(孤立した継続バイト、C0・C1・F5 以上、過長、サロゲート、U+10FFFF 超、継続バイトの誤り、最終バイトの前の制御バイト)は `KeyInvalid(読み飛ばす幅)`。UTF-8 の規則は `Std::Text.decode_scalar` と同じ。不正な UTF-8 は幅1、不正な CSI は `ESC [` と引数までの幅、不正な SS3 は幅2を読み飛ばす。
6. **時間切れ(`eof`)**: `parse_key(b, pos, eof)` の `eof` が真のとき(`host_poll` が時間切れ、または EOF)、ESC 単独は `KeyEsc`、途中の ESC 列は全体を幅つき `KeyUnknown`、途中の UTF-8 は尽きた幅の `KeyInvalid`。
7. **Reader 越しの読み**: `read_key[R: Reader](r, pending)`。`pending` は呼出し側が持つ未消費バイト(`Array[Int]`。構造体のフィールドは再代入できず、ジェネリックな構造体が無いため)。不正な列は、読み飛ばした後で `Err(IoError{kind: InvalidData})`(メッセージは `invalid UTF-8 in key input` または `malformed escape sequence in key input`)。EOF は `Ok(None)`(`pending` が空のとき)。ESC 単独の確定は、呼出し側が `host_poll(0, 50)` 程度で時間切れを見て `take_timeout(pending)` を呼ぶ(Reader には時間切れが無く、EOF と区別できないため)。
8. **Writer 越しの書き**: `write_all[W: Writer](w, bytes)`。部分書込みを反復し、進捗0は `Err(WriteZero)`、失敗は値。

## ユーザーの確認が要る点(自動承認の対象外)
- **LF と BS の扱い**(決定4): LF(Ctrl+J)を Enter に、BS(Ctrl+H)を Backspace に畳むと、`KeyCtrl(106)`・`KeyCtrl(104)` は届かない。vi 風エディタ(#98)が Ctrl+J・Ctrl+H を別のキーとして使うなら、変える。
- **不正な入力を `Err(InvalidData)` にする**(決定7): 人が打つ端末で、不正なバイトを無視する方が使いやすい可能性もある。この ADR は、不完全と不正の区別を Issue #96 の受け入れ条件どおり観察できる形にするために `Err` にした。
- **Alt+文字を `KeyUnknown`**(決定4)にした。Alt の扱いは Issue #96 の範囲外(キーの一覧に無い)。
- **全角幅**は初版の範囲外(ADR 0107)。`KeyChar` はスカラー値だけを返す。

## 未検証・制約
- 実端末での入力列(端末ごとの差)は未検証。xterm の通常モード・アプリケーションモードの矢印だけを表にした。
- `host_poll` との結び付け(ESC のタイムアウト)は、`take_timeout` の純粋な部分だけ検査した。偽端末での通し(`host_poll` を含む)は #97 の基盤ができてから。
- 解析は O(n^2) になりうる(`read_key` が毎回 `pending` から `Bytes` を作る)。端末入力は数バイトなので、初版は許容する。
