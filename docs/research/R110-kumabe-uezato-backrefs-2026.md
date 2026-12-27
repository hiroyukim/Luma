# 研究カード R110: Kumabe・Uezato 2026「On the Complexity of the Matching Problem of Regular Expressions with Backreferences」

調査日: 2026-12-27 / 対象Issue: #85(R1) / 検索記録: [regexp-survey-log.md](regexp-survey-log.md)
分類: 原著(2020年代の後続研究。理論)
確認状態: 確認済み
読んだ範囲: 抄録のみ(arXiv PDF の先頭ページ)。導入以降・証明・アルゴリズムの詳細は読んでいない

## 調査日
2026-12-27。

## 検索語
all:"regular expression matching" AND all:"linear time"(arXiv API)。全体の検索語は regexp-survey-log.md に記録。

## 検索先
arXiv API と arXiv PDF。

## 対象期間
本カードの文献の発行年は次の書誌のとおり。調査全体の対象期間は、古典(1960年代〜2009年)と2020年代の後続研究(2020〜2026年12月)。

## 採否の基準
共通基準(regexp-survey-log.md 第4節): (a)書誌を実際の取得(API/出版社ページ/論文PDF)で確認できた、(b)Lumaの目標(自作VM上・純粋Lumaで実装可能、入力長に線形、捕捉グループ、UTF-8)に関係する、(c)主張と限界を区別して書ける。確認できないものは『未確認』として検索記録に留める。

## 書誌
Soh Kumabe, Yuya Uezato, "On the Complexity of the Matching Problem of Regular Expressions with Backreferences", arXiv:2605.07289v1(cs.DS、投稿 2026-05-08)。論文の脚注は『ICALP 2026 に採択された論文の完全版』と記す(本調査では採録の独立確認はしていない)。

## DOI/URL
https://arxiv.org/abs/2605.07289

## 査読の有無
プレプリント。採択の記載は論文の自己申告で、独立には未確認

## 読んだ範囲
抄録のみ(arXiv PDF の先頭ページ)。導入以降・証明・アルゴリズムの詳細は読んでいない。

## 問題
後方参照つき正規表現の照合の細かい計算量。

## 既存方式
後方参照は表現力を広げるが ReDoS の危険を増す(論文の記述)。

## 提案方式
論文の主張: k 個の変数の k-REWB は、強指数時間仮説の下で O(n^(2k-ε)) では解けない。2-use 2-REWB は三角形検出が解けない限り n^(1+o(1)) では解けない。1回しか使わない後方参照(1-use REWB)には O(n log^2 n) のアルゴリズムを示した。

## 必要条件
後方参照を扱う場合の計算量の下界の根拠。

## 限界
理論論文で、実用エンジンの実装方針ではない。精読していない。

## 比較案
regexp-syntax-scope.md の『後方参照』の選択肢の根拠(一般には線形にならない)。

## 最小実験
後方参照は regexp_proto で `unsupported_backreference` として拒否する。

## 論文の主張と推測の区別
論文の主張: 一般の後方参照は下界がある。私の推測: Std::Regexp の初版は未対応が妥当。未検証。

## 採否と理由
採用(後方参照を初版で未対応にする根拠。ただし理論下界の引用であり、精読ではない)。
