# 研究カード R109: Uezato 2026「Product-Linear POSIX Parsing」

調査日: 2026-12-27 / 対象Issue: #85(R1) / 検索記録: [regexp-survey-log.md](regexp-survey-log.md)
分類: 原著(2020年代の後続研究。プレプリント)
確認状態: 確認済み
読んだ範囲: 本文の一部(抄録、導入の冒頭(POSIX と leftmost-first の違いの例)、関連する節見出しの確認)。アルゴリズムの詳細・証明は読んでいない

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
Yuya Uezato, "Product-Linear POSIX Parsing", arXiv:2611.34904v1(cs.FL、投稿 2026-11-25)。

## DOI/URL
https://arxiv.org/abs/2611.34904

## 査読の有無
プレプリント(査読の有無は未確認。本調査では、会議採録の記載を見つけていない)

## 読んだ範囲
本文の一部(抄録、導入の冒頭(POSIX と leftmost-first の違いの例)、関連する節見出しの確認)。アルゴリズムの詳細・証明は読んでいない。

## 問題
POSIX の最長一致規則で捕捉グループの位置を求めるアルゴリズムは、積線形 O(|E||w|) か。

## 既存方式
Thompson の構成は一致判定を積線形で行える。Okui と Suzuki のアルゴリズムは前計算後に O(|E|^2|w|)(論文の記述)。後戻り型(Perl・PCRE・JavaScript)は最初の選択肢を優先する。

## 提案方式
論文の主張: POSIX の解析と全捕捉位置を O(|E||w|) で求める最初のアルゴリズムを与えた(著者の知る限り)。作業空間 O(|E|+|w|)。テキストを後ろから走査し、状態ごとに1つの優先継続を保持する。

## 必要条件
POSIX 意味論を採用する場合の線形アルゴリズムの候補。

## 限界
プレプリントで、本調査では再現・精読していない。Luma が POSIX 意味論を採るかは未決(ADR案では leftmost-first を推奨)。

## 比較案
捕捉の意味論(leftmost-first と POSIX)の比較材料。regexp-syntax-scope.md を参照。

## 最小実験
regexp_proto は leftmost-first のみ。POSIX は未実装・未実験。

## 論文の主張と推測の区別
論文の主張: POSIX 捕捉も積線形。私の推測: 初版では不要。未検証。

## 採否と理由
保留(将来の POSIX 意味論の選択肢として記録。プレプリントの結論は再現するまで未検証として扱う)。
