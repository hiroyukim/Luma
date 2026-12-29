# ADR 0124: 偽端末つきの結合試験基盤(テスト側の仮想スクリーンと差し替え口)

日付: 2026-12-29 / 状態: **暫定(Issue #97。luma-cycle の自動承認の対象外とする点は末尾に明記)**。
根拠: Issue #97、ADR 0107(端末の Host ABI。`Host::Terminal.new(io:)` への偽 IO の注入)、ADR 0113、CLAUDE.md 4節・5節。`docs/spec/` と CLAUDE.md は編集していない。

## 決定(暫定判断)
1. **本体(`lib/`)は変えない**。差し替え口は、`Host::Fds.new(stdin:, stdout:, ...)` が IO を注入できること、`Host::Terminal` が `raw!`・`cooked!`・`winsize`・`tty?`・`wait_readable` を持つ偽 IO を受けること(ADR 0107)で足りる。
2. 偽の端末(`HostTermHelpers::FakeTty`)は、キー列(`input`)・サイズ・書かれたバイト(`written`)・操作の順(`log`)を記録する(#102 で作成済み)。#97 はこれを標準入力と標準出力の両方に使う `TermScreenHelpers#screen_fds` と `run_on_screen` を足す。
3. **仮想スクリーンは `test/term_screen_helpers.rb` に置く**(本体に入れない)。解釈する列は、CR・LF・BS・TAB、CSI の `H f A B C D G d J K m` と `?…h/l`(無視)に限る。それ以外は黙って捨てず `unknown` に残す。全角幅(2セル)・結合文字・代替画面・スクロール領域・色の保持は**解釈しない**(1文字=1セル)。
4. 実 PTY は範囲外(Issue 本文どおり)。CLI の別プロセス検査は、パイプ(非 TTY)の標準入力で行う(偽の端末を別プロセスへ渡す口は作らない)。
5. raw の対・非 TTY の InvalidInput の網羅は #102 のテスト(`test/unit/host_term_builtins_test.rb` ほか)が持つ。#97 は同じ規則を、入力列 → 画面の経路から重ねて検査するだけで、重複して増やさない。

## 自動承認の対象外にすべき点
- 手順3の「解釈する列の範囲」は、Std::Terminal(#96)・エディタ(#94)が使う列の集合に依存する。それらが別の列(例: `CSI s/u`、`CSI n S/T`)を使うと決めたら、仮想スクリーンを足す必要がある。範囲は #96/#94 の確定後に見直す(人が確認する)。

## 制約
- 仮想スクリーンは実端末の挙動の近似で、実端末との一致は未検証(PTY を使わない方針のため)。
