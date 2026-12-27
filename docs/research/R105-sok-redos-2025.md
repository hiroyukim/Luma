# 研究カード R105: Bhuiyan ほか 2025「SoK: A Literature and Engineering Review of ReDoS」

調査日: 2026-12-27 / 対象Issue: #85(R1) / 検索記録: [regexp-survey-log.md](regexp-survey-log.md)
分類: サーベイ(2024〜2025。ReDoS の文献と実エンジンの調査)
確認状態: 確認済み
読んだ範囲: 本文の一部(題名・抄録・導入、Thompson と Spencer の2モデルの節、エンジンの防御の調査の節、表の一部)。17ページ全体の精読ではない。参考文献は未検証

## 調査日
2026-12-27。

## 検索語
all:"regular expression" AND all:survey / ReDoS survey(arXiv API)。Crossref 書誌検索。全体の検索語は regexp-survey-log.md に記録。

## 検索先
arXiv API と arXiv PDF、Crossref REST API。

## 対象期間
本カードの文献の発行年は次の書誌のとおり。調査全体の対象期間は、古典(1960年代〜2009年)と2020年代の後続研究(2020〜2026年12月)。

## 採否の基準
共通基準(regexp-survey-log.md 第4節): (a)書誌を実際の取得(API/出版社ページ/論文PDF)で確認できた、(b)Lumaの目標(自作VM上・純粋Lumaで実装可能、入力長に線形、捕捉グループ、UTF-8)に関係する、(c)主張と限界を区別して書ける。確認できないものは『未確認』として検索記録に留める。

## 書誌
Masudul Hasan Masud Bhuiyan, Berk Çakar, Ethan H. Burmane, James C. Davis, Cristian-Alexandru Staicu, "SoK: A Literature and Engineering Review of Regular Expression Denial of Service (ReDoS)", Proceedings of the 20th ACM Asia Conference on Computer and Communications Security (ASIA CCS '25), 2025, pp.1659-1675。arXiv:2406.11618(v4)。

## DOI/URL
https://doi.org/10.1145/3708821.3733912、https://arxiv.org/abs/2406.11618

## 査読の有無
会議論文(ASIA CCS '25)。査読運用は今回未確認(Crossref の type は proceedings-article)

## 読んだ範囲
本文の一部(題名・抄録・導入、Thompson と Spencer の2モデルの節、エンジンの防御の調査の節、表の一部)。17ページ全体の精読ではない。参考文献は未検証。

## 問題
ReDoS の研究を体系化し、主流エンジンが防御をどこまで実装したかを調べる。

## 既存方式
多くの先行研究が Thompson(1968)と Spencer(1994)の2モデルに依存する、と述べる。

## 提案方式
35本の ReDoS 論文の文献調査と、主流の正規表現エンジンの調査(エンジニアリング調査)。論文の観察: 多くの主流エンジンが部分的または完全な防御を導入しており、脅威モデルの一部は古くなった。V8 は 2021年に Thompson 型の非後戻りエンジンを追加(線形、未対応機能はエラー)、Rust と Go は Thompson 型で安全、RE2 と Hyperscan は ReDoS に強いと知られる、と表にまとめる。

## 必要条件
(論文から)線形時間を保証するには、後方参照などの機能を制限するか、メモ化・Thompson 型・微分を用いる。表現力と予測可能な最悪時間の間にトレードオフがある。

## 限界
セキュリティ視点の調査で、実装の命令数やメモリの比較ではない。「誤り・脆弱性が防御で消えた」ことは、エンジンの版と設定に依存する(論文自身が、防御が既定で無効の例を挙げている)。

## 比較案
『線形時間の保証』の観点で方式A〜Eを比べる際の背景。regexp-comparison.md を参照。

## 最小実験
ReDoS 型入力の候補(入れ子の量指定子など)の選定の参考にした。regexp-experiment-plan.md のコーパスを参照。

## 論文の主張と推測の区別
論文の主張: 防御の導入が進んだ。私の推測: Luma の初版も『未対応機能はエラー』にする設計が妥当。未検証: 各エンジンの具体的な性能。

## 採否と理由
採用(サーベイとして背景・分類に使う)。サーベイ自体は『正規表現照合方式の比較』ではなく ReDoS が主題である点を、survey-log に記録する。
