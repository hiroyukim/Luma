# 研究カード R103: Owens, Reppy, Turon 2009「Regular-expression derivatives re-examined」

調査日: 2026-12-27 / 対象Issue: #85(R1) / 検索記録: [regexp-survey-log.md](regexp-survey-log.md)
分類: 古典(2009。微分の再検討。最新理論ではない)
確認状態: 確認済み(抄録のみ)
読んだ範囲: 抄録のみ(Crossref の abstract フィールドの冒頭約700字)。本文・証明・付録・成果物は未読

## 調査日
2026-12-27。

## 検索語
Regular-expression derivatives re-examined(Crossref 書誌検索)。全体の検索語は regexp-survey-log.md に記録。

## 検索先
Crossref REST API。

## 対象期間
本カードの文献の発行年は次の書誌のとおり。調査全体の対象期間は、古典(1960年代〜2009年)と2020年代の後続研究(2020〜2026年12月)。

## 採否の基準
共通基準(regexp-survey-log.md 第4節): (a)書誌を実際の取得(API/出版社ページ/論文PDF)で確認できた、(b)Lumaの目標(自作VM上・純粋Lumaで実装可能、入力長に線形、捕捉グループ、UTF-8)に関係する、(c)主張と限界を区別して書ける。確認できないものは『未確認』として検索記録に留める。

## 書誌
Scott Owens, John Reppy, Aaron Turon, "Regular-expression derivatives re-examined", Journal of Functional Programming, 19(2), 173-190, 2009年3月(Crossref)。

## DOI/URL
https://doi.org/10.1017/S0956796808007090(Crossref の DOI は小文字表記 10.1017/s0956796808007090)

## 査読の有無
学術誌(JFP)掲載。査読運用は今回未確認

## 読んだ範囲
抄録のみ(Crossref の abstract フィールドの冒頭約700字)。本文・証明・付録・成果物は未読。

## 問題
(抄録)微分は古い優雅な技法だが忘れられている。2つの関数型言語実装での経験を報告する。

## 既存方式
(抄録)DFAへコンパイルする技法として微分を挙げる。比較対象の詳細は未読。

## 提案方式
(抄録)基本の実装は単純で、大きな文字集合(Unicode など)へ拡張する方法を示す、と書かれている。後続の記述は抄録の途中までしか読んでいない。

## 必要条件
(抄録から)大きな文字集合を扱うために、文字を個別に列挙しない扱い(文字クラスの分割など)が要ると思われる(推測)。

## 限界
抄録のみで、性能・限界・捕捉グループの扱いは読んでいない。

## 比較案
方式Dの実装報告として、regexp-comparison.md で参照する。

## 最小実験
未実施(後続Issueの実験案を regexp-experiment-plan.md に記載)。

## 論文の主張と推測の区別
論文の主張(抄録): 実装が単純で Unicode へ拡張できる。私の推測: 自作VMでもデータ型で実装できる。未検証。

## 採否と理由
保留(抄録のみのため採否の根拠にしない)。本文の精読が R1 実験の前提。
