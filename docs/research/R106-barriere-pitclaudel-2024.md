# 研究カード R106: Barrière・Pit-Claudel 2024「Linear Matching of JavaScript Regular Expressions」

調査日: 2026-12-27 / 対象Issue: #85(R1) / 検索記録: [regexp-survey-log.md](regexp-survey-log.md)
分類: 原著(2020年代の後続研究)
確認状態: 確認済み
読んだ範囲: 本文の一部(抄録、導入、貢献の表、NFA シミュレーション・PikeVM・lazy DFA の背景説明)。証明・各アルゴリズムの詳細・付録・実験の節は読んでいない

## 調査日
2026-12-27。

## 検索語
all:"linear matching" AND all:JavaScript AND all:regular(arXiv API)。Crossref DOI 照合。全体の検索語は regexp-survey-log.md に記録。

## 検索先
arXiv API と arXiv PDF、Crossref REST API。

## 対象期間
本カードの文献の発行年は次の書誌のとおり。調査全体の対象期間は、古典(1960年代〜2009年)と2020年代の後続研究(2020〜2026年12月)。

## 採否の基準
共通基準(regexp-survey-log.md 第4節): (a)書誌を実際の取得(API/出版社ページ/論文PDF)で確認できた、(b)Lumaの目標(自作VM上・純粋Lumaで実装可能、入力長に線形、捕捉グループ、UTF-8)に関係する、(c)主張と限界を区別して書ける。確認できないものは『未確認』として検索記録に留める。

## 書誌
Aurèle Barrière, Clément Pit-Claudel, "Linear Matching of JavaScript Regular Expressions", Proceedings of the ACM on Programming Languages 8(PLDI), Article 201, 2024年6月。arXiv:2311.17620(v2)。

## DOI/URL
https://doi.org/10.1145/3656431、https://arxiv.org/abs/2311.17620

## 査読の有無
査読つき(PLDI 2024。PACMPL の PLDI 号。査読運用の詳細は未確認)

## 読んだ範囲
本文の一部(抄録、導入、貢献の表、NFA シミュレーション・PikeVM・lazy DFA の背景説明)。証明・各アルゴリズムの詳細・付録・実験の節は読んでいない。

## 問題
現代の正規表現(捕捉グループ・後方参照・先読み・後読み)は、古典的な正規表現と違い、照合が指数時間になりうる。JavaScript の意味でどこまで線形時間で照合できるか。

## 既存方式
後戻りエンジン(全機能、最悪指数)と、V8Linear 等の線形エンジン(後方参照・先読みなし)。NFA シミュレーションとして Thompson 型と PikeVM、メモ化つき後戻り、lazy DFA(捕捉なし)を整理している。

## 提案方式
論文の主張: 従来より広い JavaScript の部分集合を線形時間で照合できると特定し、先行アルゴリズムが誤り・非効率・過度に制限的だった例を見つけ、修正した。捕捉グループを含む量指定子の線形アルゴリズム、捕捉なし後読みの線形アルゴリズム、JavaScript の性質を使った先読み・後読み(捕捉あり)の線形アルゴリズムを提案した(後者は追加の空間を要する)。OCaml のプロトタイプで検証し、一部は V8 へ取り込まれた、と述べる。

## 必要条件
NFA シミュレーションに、捕捉・先読み用の拡張(追加のスレッド状態、表)を足す。Luma でも Pike VM の拡張として書ける見込みだが(推測)、詳細アルゴリズムは未読。

## 限界
JavaScript の意味に特化している。後方参照は線形にできない(論文の導入が、後方参照は NP 困難と述べる先行結果を引用)。Luma の意味(leftmost-first 等)を採るかは別途決める。提案の表にある一部は追加空間 O(|r|×|s|) を要する。

## 比較案
方式A(Pike VM)の拡張で先読み等をどこまで足せるかの根拠。regexp-syntax-scope.md を参照。

## 最小実験
Luma 実装では、先読み・後読みは初版に含めず、Pike VM の捕捉と非貪欲を先に検証した(regexp_proto)。先読みの実験は未実施。

## 論文の主張と推測の区別
論文の主張: 広い JS 部分集合を線形で照合できる。私の推測: Luma は初版でこの拡張を持たなくてよい。未検証: Luma 上での追加メモリ・命令数。

## 採否と理由
採用(Pike VM が捕捉と非貪欲の土台になる根拠、先読みを将来拡張にできる根拠)。先読みの採否は ADR で決める(初版は未対応を推奨)。
