# 研究カード R108: Le Glaunec・Kong・Mamouras 2023「Regular Expression Matching using Bit Vector Automata」

調査日: 2026-12-27 / 対象Issue: #85(R1) / 検索記録: [regexp-survey-log.md](regexp-survey-log.md)
分類: 原著(2020年代の後続研究。bit-parallel 系)
確認状態: 確認済み(抄録のみ)
読んだ範囲: 抄録のみ(Crossref の abstract フィールド)。本文・証明・付録・成果物は未読

## 調査日
2026-12-27。

## 検索語
bit-parallel regular expression matching SIMD(Crossref 書誌検索)。全体の検索語は regexp-survey-log.md に記録。

## 検索先
Crossref REST API(検索と書誌確認)。arXiv では題名検索で見つからなかった。

## 対象期間
本カードの文献の発行年は次の書誌のとおり。調査全体の対象期間は、古典(1960年代〜2009年)と2020年代の後続研究(2020〜2026年12月)。

## 採否の基準
共通基準(regexp-survey-log.md 第4節): (a)書誌を実際の取得(API/出版社ページ/論文PDF)で確認できた、(b)Lumaの目標(自作VM上・純粋Lumaで実装可能、入力長に線形、捕捉グループ、UTF-8)に関係する、(c)主張と限界を区別して書ける。確認できないものは『未確認』として検索記録に留める。

## 書誌
Alexis Le Glaunec, Lingkun Kong, Konstantinos Mamouras, "Regular Expression Matching using Bit Vector Automata", Proceedings of the ACM on Programming Languages 7(OOPSLA1), 2023年4月(Crossref)。

## DOI/URL
https://doi.org/10.1145/3586044

## 査読の有無
査読つき(PACMPL OOPSLA 号。査読運用の詳細は未確認)

## 読んだ範囲
抄録のみ(Crossref の abstract フィールド)。本文・証明・付録・成果物は未読。

## 問題
(抄録)自動機ベースの照合でも、有界反復(カウンティング)を含むパターンで性能が大きく劣化することがある。

## 既存方式
(抄録)後戻りと自動機ベースの2分類。

## 提案方式
(抄録)非決定性ビットベクタ自動機(NBVA)という新しいモデルと、それに基づく照合アルゴリズムを提案し、BVA-Scan というエンジンで実装した。有界反復の上限に依存しない時間で照合できる正規表現のクラスがある、と述べる。

## 必要条件
(抄録から)ビット列の演算。Luma の Int は任意精度なので、ビット演算の表現は容易だが、速度は未計測(推測)。

## 限界
抄録のみで、捕捉グループ・Unicode・メモリの扱いは未読。

## 比較案
方式E(bit-parallel/bit-vector)の代表。有界反復 {m,n} の扱いで効く可能性がある(推測)。

## 最小実験
未実施。

## 論文の主張と推測の区別
論文の主張(抄録): 有界反復の上限に依存しない時間のクラスがある。私の推測: 初版は {m,n} を展開(または非対応)にして、後続で検討できる。未検証。

## 採否と理由
保留(抄録のみ。{m,n} の扱いの後続候補として記録)。
