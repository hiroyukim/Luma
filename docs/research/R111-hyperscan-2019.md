# 研究カード R111: Wang ほか 2019「Hyperscan: A Fast Multi-pattern Regex Matcher for Modern CPUs」

調査日: 2026-12-27 / 対象Issue: #85(R1) / 検索記録: [regexp-survey-log.md](regexp-survey-log.md)
分類: 原著(2019。2020年代の直前。SIMD・複数パターン照合)
確認状態: 確認済み(抄録のみ)
読んだ範囲: USENIX の論文ページの抄録と書誌のみ。論文PDF・成果物(実装)は未読。『Glushkov 型』という特徴づけは RE#(R107)の記述による二次情報

## 調査日
2026-12-27。

## 検索語
Hyperscan: A Fast Multi-pattern Regex Matcher for Modern CPUs(題名で USENIX のページを取得)。全体の検索語は regexp-survey-log.md に記録。

## 検索先
usenix.org の論文ページ(NSDI '19)。Crossref の書誌検索では見つからなかった。

## 対象期間
本カードの文献の発行年は次の書誌のとおり。調査全体の対象期間は、古典(1960年代〜2009年)と2020年代の後続研究(2020〜2026年12月)。

## 採否の基準
共通基準(regexp-survey-log.md 第4節): (a)書誌を実際の取得(API/出版社ページ/論文PDF)で確認できた、(b)Lumaの目標(自作VM上・純粋Lumaで実装可能、入力長に線形、捕捉グループ、UTF-8)に関係する、(c)主張と限界を区別して書ける。確認できないものは『未確認』として検索記録に留める。

## 書誌
Xiang Wang, Yang Hong, Harry Chang, KyoungSoo Park, Geoff Langdale, Jiayu Hu, Heqing Zhu, "Hyperscan: A Fast Multi-pattern Regex Matcher for Modern CPUs", 16th USENIX Symposium on Networked Systems Design and Implementation (NSDI 19), 2019。

## DOI/URL
https://www.usenix.org/conference/nsdi19/presentation/wang-xiang

## 査読の有無
会議論文(NSDI '19)。査読運用は今回未確認

## 読んだ範囲
USENIX の論文ページの抄録と書誌のみ。論文PDF・成果物(実装)は未読。『Glushkov 型』という特徴づけは RE#(R107)の記述による二次情報。

## 問題
(抄録)ネットワークセキュリティ用途で、大量のパターンに対する高スループットの照合。

## 既存方式
(抄録)既存の解法との違いとして、文字列照合を正規表現照合の一部に取り込む。

## 提案方式
(抄録)グラフ分解で正規表現を文字列照合と有限オートマトン照合の列に変換し、SIMD で両方を高速化する。Snort の性能が実トラフィックで 8.7倍になった、と述べる(論文の主張で、本調査では未検証)。

## 必要条件
SIMD 命令。Luma の自作VMには SIMD が無いので、そのままは使えない(推測)。

## 限界
抄録のみ。複数パターン・ネットワーク用途で、Std::Regexp の用途(単一パターン・捕捉)とは異なる。

## 比較案
方式E(bit-parallel/SIMD)の代表。ただし Luma の VM では SIMD を使えないため、命令数の比較の対象にしにくい。

## 最小実験
未実施。

## 論文の主張と推測の区別
論文の主張(抄録): 8.7倍。私の推測: Luma の初版には不向き。未検証。

## 採否と理由
不採用(初版)。理由: SIMD に依存し、自作VMの命令数の指標に載らない。ただし分解の考え方(リテラルの先行検索)は、後続で検討できる(推測)。
