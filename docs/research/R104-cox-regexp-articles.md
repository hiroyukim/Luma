# 研究カード R104: Russ Cox の解説記事3本(2007・2009・2010)

調査日: 2026-12-27 / 対象Issue: #85(R1) / 検索記録: [regexp-survey-log.md](regexp-survey-log.md)
分類: 公開成果物(解説記事。査読なし。古典の実装解説)
確認状態: 確認済み(本文を部分的に読んだ)
読んだ範囲: 本文(3記事の節見出しを全て確認し、Pike VM、捕捉の扱い、あいまいな部分一致、RE2 の解析・国際化・テストの節を読んだ)。記事内のコード・性能グラフ・全節は精読していない

## 調査日
2026-12-27。

## 検索語
Regular Expression Matching Can Be Simple And Fast(記事題名で取得)、同シリーズの2本。全体の検索語は regexp-survey-log.md に記録。

## 検索先
swtch.com(著者サイト)の3記事を取得。

## 対象期間
本カードの文献の発行年は次の書誌のとおり。調査全体の対象期間は、古典(1960年代〜2009年)と2020年代の後続研究(2020〜2026年12月)。

## 採否の基準
共通基準(regexp-survey-log.md 第4節): (a)書誌を実際の取得(API/出版社ページ/論文PDF)で確認できた、(b)Lumaの目標(自作VM上・純粋Lumaで実装可能、入力長に線形、捕捉グループ、UTF-8)に関係する、(c)主張と限界を区別して書ける。確認できないものは『未確認』として検索記録に留める。

## 書誌
Russ Cox, "Regular Expression Matching Can Be Simple And Fast (but is slow in Java, Perl, PHP, Python, Ruby, ...)"(記事内の日付 January 2007。取得したタイトルは前半部)、"Regular Expression Matching: the Virtual Machine Approach"(December 2009)、"Regular Expression Matching in the Wild"(March 2010)。著者サイトの記事で、雑誌・会議の論文ではない。

## DOI/URL
https://swtch.com/~rsc/regexp/regexp1.html、https://swtch.com/~rsc/regexp/regexp2.html、https://swtch.com/~rsc/regexp/regexp3.html

## 査読の有無
なし(著者の技術解説。査読なし)

## 読んだ範囲
本文(3記事の節見出しを全て確認し、Pike VM、捕捉の扱い、あいまいな部分一致、RE2 の解析・国際化・テストの節を読んだ)。記事内のコード・性能グラフ・全節は精読していない。

## 問題
後戻り型の実装が一部の入力で指数時間になる。NFA/DFA での照合で避けられるが、捕捉(部分一致)の扱いが課題になる。

## 既存方式
後戻り(Perl など)。Thompson の NFA 同時シミュレーション。DFA キャッシュ。

## 提案方式
(記事の構成)正規表現を VM の命令列へコンパイルし、(1)再帰的後戻り、(2)Thompson 型のスレッドリスト、(3)スレッドごとに保存位置(捕捉)を持つ Pike 型、を同じ命令集合で実装して比較する。Pike 型は『同じ PC のスレッドは1つだけ残す(保存位置は未来の実行に影響しないため)』と説明される。優先順位つきの分岐命令で貪欲・非貪欲を表す。RE2 の記事では、後方参照など自動機で効率よく実装できない機能を捨てる代わりに解析ができる、と述べ、小さな式・入力の網羅的テストと PCRE との照合を行う、と書く。

## 必要条件
命令列の VM、スレッドリスト、保存位置の複製。Luma では配列の複製コストが捕捉つきの主なコストになる(推測)。

## 限界
記事は著者の見解を含む解説で査読を経ていない。性能の数値は当時(2007〜2010年)の環境のもので、Luma へは外挿できない。Unicode は RE2 の General Category と Script のみ(2010年時点の記述)。

## 比較案
方式A(Pike VM)と方式B(後戻り)、方式C(lazy DFA)の実装上の根拠。regexp-comparison.md を参照。

## 最小実験
記事の枠組み(同じ命令集合で後戻りと Pike VM を比べる、小さい入力の網羅的テスト)を参考に、独立に regexp_proto を書いた(コードは転載していない)。

## 論文の主張と推測の区別
記事の主張: Pike 型で線形、後方参照は捨てる。私の推測: 同じ構成が Luma 上の初版として最小。未検証: Luma 上の命令数。

## 採否と理由
採用(方式Aの実装設計の主な参照。ただし査読された論文ではなく、解説である点を明記する)。
