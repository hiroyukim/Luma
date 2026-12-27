# 研究カード R107: Varatalu・Veanes・Ernits 2025「RE#: High Performance Derivative-Based Regex Matching ...」

調査日: 2026-12-27 / 対象Issue: #85(R1) / 検索記録: [regexp-survey-log.md](regexp-survey-log.md)
分類: 原著(2020年代の後続研究。微分に基づく方式)
確認状態: 確認済み
読んだ範囲: 本文の一部(抄録、導入、DFA 状態の fallback に関する節、評価の設定、関連研究の末尾)。形式化・証明・各ベンチマーク結果の詳細は読んでいない

## 調査日
2026-12-27。

## 検索語
all:"RE#" AND all:derivative AND all:regex(arXiv API)。Crossref DOI 照合。全体の検索語は regexp-survey-log.md に記録。

## 検索先
arXiv API と arXiv PDF、Crossref REST API。

## 対象期間
本カードの文献の発行年は次の書誌のとおり。調査全体の対象期間は、古典(1960年代〜2009年)と2020年代の後続研究(2020〜2026年12月)。

## 採否の基準
共通基準(regexp-survey-log.md 第4節): (a)書誌を実際の取得(API/出版社ページ/論文PDF)で確認できた、(b)Lumaの目標(自作VM上・純粋Lumaで実装可能、入力長に線形、捕捉グループ、UTF-8)に関係する、(c)主張と限界を区別して書ける。確認できないものは『未確認』として検索記録に留める。

## 書誌
Ian Erik Varatalu, Margus Veanes, Juhan-Peep Ernits, "RE#: High Performance Derivative-Based Regex Matching with Intersection, Complement and Lookarounds", Proceedings of the ACM on Programming Languages 9(POPL), 2025年1月(Crossref の issue 欄が POPL)。arXiv:2407.20479(v1)。

## DOI/URL
https://doi.org/10.1145/3704837、https://arxiv.org/abs/2407.20479

## 査読の有無
査読つき(PACMPL の POPL 号。査読運用の詳細は未確認)

## 読んだ範囲
本文の一部(抄録、導入、DFA 状態の fallback に関する節、評価の設定、関連研究の末尾)。形式化・証明・各ベンチマーク結果の詳細は読んでいない。

## 問題
非後戻りの照合は標準の正規表現にしか使えない、という通念を破り、積集合・補集合・先読み/後読みを入力線形で扱えるか。

## 既存方式
Thompson 型(RE2、Rust)と、Glushkov 型(Hyperscan。論文の記述)。

## 提案方式
論文の主張: 記号的微分に基づき、後戻りせず、入力に線形(理論と実験)。評価では、Rust の次に速いエンジンより基準で 71% 以上速く、拡張ベンチマークでは桁違いに速い、と報告する(この数値は論文の主張であり、本調査では再現していない)。

## 必要条件
微分の簡約、文字集合の記号的な表現、DFA 状態の遅延構築。

## 限界
論文自身の記述: 評価では捕捉グループなどの機能を要するベンチマークを比較から除外した。DFA 状態が増えすぎたときの NFA への fallback は RE# では未対応。捕捉グループの対応は今後の課題として挙げている(Laurikari の tagged NFA などを案とする)。最悪の DFA 状態数は式の大きさに指数になりうる(論文の記述)。

## 比較案
方式D(微分/遅延DFA)の代表。regexp-comparison.md を参照。

## 最小実験
未実施。regexp-experiment-plan.md に、基準実装と同じコーパスで微分を実装する場合の指標を記載。

## 論文の主張と推測の区別
論文の主張: 入力線形、既存より高速。私の推測: 捕捉が要る Std::Regexp では、初版は Pike VM、微分は判定・位置探索の高速化として後続の研究課題。未検証: Luma 上での命令数。

## 採否と理由
保留(採用候補の第2方式として比較実験の対象にする。捕捉グループ未対応のため、単独では Std::Regexp の要件を満たさない)。
