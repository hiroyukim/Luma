# 研究カード R112: 公開実装(RE2、Rust regex / regex-automata、Hyperscan)の資料としての確認

調査日: 2026-12-27 / 対象Issue: #85(R1) / 検索記録: [regexp-survey-log.md](regexp-survey-log.md)
分類: 公開成果物(実装・文書。査読なし)
確認状態: 確認済み(ドキュメントとライセンスのみ)
読んだ範囲: 成果物のドキュメント(RE2 の syntax.txt、Rust regex と regex-automata の README、各 LICENSE ファイル)のみ。ソースコードは読んでいない。コードの転載・vendor化・依存はしない

## 調査日
2026-12-27。

## 検索語
(検索ではなく、既知の公開リポジトリの文書を直接取得)。全体の検索語は regexp-survey-log.md に記録。

## 検索先
GitHub の raw ファイル(google/re2、rust-lang/regex、intel/hyperscan、VectorCamp/vectorscan の LICENSE)。

## 対象期間
本カードの文献の発行年は次の書誌のとおり。調査全体の対象期間は、古典(1960年代〜2009年)と2020年代の後続研究(2020〜2026年12月)。

## 採否の基準
共通基準(regexp-survey-log.md 第4節): (a)書誌を実際の取得(API/出版社ページ/論文PDF)で確認できた、(b)Lumaの目標(自作VM上・純粋Lumaで実装可能、入力長に線形、捕捉グループ、UTF-8)に関係する、(c)主張と限界を区別して書ける。確認できないものは『未確認』として検索記録に留める。

## 書誌
google/re2(doc/syntax.txt、LICENSE)、rust-lang/regex(README.md、LICENSE-MIT)、rust-lang/regex の regex-automata(README.md)、intel/hyperscan(LICENSE)。版・コミットは取得時の既定ブランチの先頭で、固定していない。

## DOI/URL
https://github.com/google/re2、https://github.com/rust-lang/regex、https://github.com/intel/hyperscan

## 査読の有無
なし(公開実装)

## 読んだ範囲
成果物のドキュメント(RE2 の syntax.txt、Rust regex と regex-automata の README、各 LICENSE ファイル)のみ。ソースコードは読んでいない。コードの転載・vendor化・依存はしない。

## 問題
実用エンジンが、どの構文を線形時間のために捨てているか。

## 既存方式
RE2: syntax.txt は後方参照(\1、\g、\k など)と先読み((?=re)、(?!re))を『NOT SUPPORTED』と明記する。Rust regex: README は、look-around と後方参照のように効率よく実装できない機能を含まず、最悪時間が線形(O(m*n))と述べ、&[u8] API では Unicode モードを無効にできる。regex-automata の README は『有限オートマトンの実装で、全ての検索で最悪 O(m*n) を保証する』と述べる。

## 提案方式
(成果物の設計方針)機能を制限して最悪時間を保証する。Luma の方針と同じ方向(推測)。

## 必要条件
本調査では実装を使わない。

## 限界
ドキュメントのみの確認で、実装の内部(Pike VM と lazy DFA の使い分け等)は、R104・R106 の記述を通した二次情報。ライセンス: RE2 は BSD 系(3条項。LICENSE の冒頭を確認)、Rust regex は MIT または Apache-2.0 の選択、Hyperscan は BSD(LICENSE の冒頭に 'BSD License' と明記)。Unicode テーブルは Unicode ライセンス(regex の README)。Luma へはコードを転載しない。

## 比較案
構文範囲の根拠(regexp-syntax-scope.md)。

## 最小実験
なし。

## 論文の主張と推測の区別
成果物の主張: 線形時間の保証と引き換えの機能制限。私の推測: Luma も同様。未検証。

## 採否と理由
採用(構文範囲の先例として参照)。依存・vendor化・転載はしない。
