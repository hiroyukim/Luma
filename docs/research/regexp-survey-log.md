# R1 正規表現エンジン: 文献検索の記録

調査日(検索日): 2026-12-27 / 対象Issue: #85 / 設計書: docs/spec/compiler_blueprint.md v0.8 の9節・12節 R1・14節

## 1. 対象期間と「最新」の根拠

- 検索日は 2026-12-27。対象期間は、古典(1960年代〜2010年)と、2020年代の後続研究(2020〜2026年12月)。
- 「最新」と呼ぶのは、検索日と期間を上に記録したうえで、2020年代に発表された原著・サーベイ(R105〜R111 のうち 2023〜2026 年のもの)に限る。Thompson(1968)、Brzozowski(1964)、Owens ほか(2009)、Cox の記事(2007〜2010)は古典・既存実装の解説であり、最新理論とは呼ばない。
- 検索は arXiv API(題名・全文メタデータ)、Crossref REST API(書誌検索)、出版社・著者サイトのページ取得で行った。WebSearch 型の汎用検索は、このエージェントには無く、使っていない。Google Scholar、DBLP、ACM Digital Library、IEEE Xplore の全文検索は**未実施**(検索網羅性の限界)。

## 2. 検索語と結果(arXiv API・Crossref)

| # | 検索先 | 検索語 | 結果の要点 |
|---|---|---|---|
| 1 | arXiv | all:"regular expression" AND all:survey | SoK ReDoS(2406.11618)ほか。正規表現照合方式の一般的サーベイは見つからず |
| 2 | arXiv | all:"regular expression matching" AND all:"linear time" | Kumabe・Uezato 2026(2605.07289)、Uezato 2026(2611.34904)、Backurs・Indyk 2015(未取得。参考のみ) |
| 3 | arXiv | all:ReDoS AND all:survey | SoK ReDoS(2406.11618) |
| 4 | arXiv | all:"regular expression" AND all:derivatives | 2012〜2025年の微分関連多数。RE#(2407.20479)を後続研究として選定 |
| 5 | arXiv | all:"RE#" AND all:derivative AND all:regex | RE#(2407.20479)、Çakar ほか 2026(2603.00311、テスト手法。未精読) |
| 6 | arXiv | all:"linear matching" AND all:JavaScript AND all:regular | Barrière・Pit-Claudel(2311.17620) |
| 7 | arXiv | all:"selective memoization" AND all:ReDoS | 0件(Crossref で書誌のみ確認。第3節) |
| 8 | arXiv | all:POSIX AND all:"regular expression" AND all:parsing AND all:derivatives | Sulzmann・Lu 2016(1604.06644。未精読) |
| 9 | arXiv | all:Hyperscan AND all:"regular expression" | Hyperflex(2512.07123。SIMD の DFA。未精読) |
| 10 | arXiv | all:"regular expression" AND all:"lazy DFA" / all:"Pike" | 0件 |
| 11 | arXiv | all:regex AND all:"capture groups" AND all:automata AND all:linear | Havlena ほか 2022(2205.12114。後方参照と register set automata。未精読) |
| 12 | arXiv | all:"bit-parallel" AND all:"regular expression" | 該当する原著は見つからず(グラフ上の正規パス問い合わせのみ) |
| 13 | arXiv | all:"regex" AND all:"lookahead" AND all:"linear" | Barrière・Pit-Claudel |
| 14 | Crossref | Regular-expression derivatives re-examined | Owens ほか 2009(JFP)を確認 |
| 15 | Crossref | Hyperscan: A Fast Multi-pattern Regex Matcher for Modern CPUs | 見つからず → USENIX のページを直接取得して確認(R111) |
| 16 | Crossref | Using Selective Memoization to Defeat ReDoS | Davis ほか 2021(IEEE S&P)の書誌のみ確認。EPTCS 446.1(2026)も書誌のみ |
| 17 | Crossref | NFAs with tagged transitions ... | Laurikari 2000(SPIRE)の書誌のみ確認 |
| 18 | Crossref | survey of regular expression matching algorithms(2019年以降) | 一般的サーベイは見つからず |
| 19 | Crossref | bit-parallel regular expression matching SIMD(2019年以降) | Le Glaunec ほか 2023(10.1145/3586044)を確認(R108) |
| 20 | Crossref | regex engine ReDoS-safe non-backtracking engine design | Davis ほか 2019「Rethinking Regex engines to address ReDoS」(FSE 2019)の書誌のみ確認 |

検索の結果は、取得できたメタデータに限る。ヒットしなかったことは、文献が存在しないことの証明ではない。

## 3. 書誌のみ確認(カードを作っていない文献)

次は書誌の存在を取得で確認したが、内容を読んでいない。内容を根拠にした判断はしない。

- Davis, Servant, Lee, "Using Selective Memoization to Defeat Regular Expression Denial of Service (ReDoS)", 2021 IEEE Symposium on Security and Privacy(DOI 10.1109/sp40001.2021.00032。Crossref)。
- Berglund, van der Merwe, le Roux, "Selective Memoization for Efficient Backtracking Regular Expression Matching", EPTCS 446.1, 2026-06(DOI 10.4204/eptcs.446.1。Crossref)。
- Laurikari, "NFAs with tagged transitions, their conversion to deterministic automata and application to regular expressions", SPIRE 2000(DOI 10.1109/spire.2000.878194。Crossref)。捕捉つき DFA/NFA の起点として RE#・Barrière の本文が引用している。
- Sulzmann, Lu, "POSIX Regular Expression Parsing with Derivatives", FLOPS 2014 の LNCS 章(DOI 10.1007/978-3-319-07151-0_13。Crossref)。
- Davis ほか "Rethinking Regex engines to address ReDoS", ESEC/FSE 2019(DOI 10.1145/3338906.3342509。Crossref)。
- Çakar, Lee, Davis, "Towards the Systematic Testing of Regular Expression Engines", arXiv:2603.00311(2026-02。差分テストと変成テストの文脈。抄録と導入の冒頭のみ)。
- Havlena ほか, "Towards Efficient Matching of Regexes with Backreferences using Register Set Automata", arXiv:2205.12114(抄録は読んでいない。題名とメタデータのみ)。
- Spencer 1994、Pike 1987(sam エディタ)、McNaughton・Yamada 1960、Glushkov 1961、Antimirov 1996 などは、R104〜R107 の本文中の引用として名前を見たもので、**原著は取得していない**。書誌は未確認。

## 4. 採否の基準(事前に固定)

1. 実際の取得(API・出版社ページ・PDF)で書誌を確認できたものだけを書誌として書く。確認できないものは『未確認』にする。
2. 調査順: サーベイ → 代表的原著 → 後続研究 → 公開成果物 → 小実験。
3. Luma の目標(自作VM上・純粋 Luma で実装、入力長に線形、捕捉グループ、UTF-8、決定的な命令数の指標)に関係すること。
4. 論文の結論は『主張』として書き、再現していないものは未検証と書く。

## 5. サーベイ/レビューを探した結果

- **見つかった**: 「SoK: A Literature and Engineering Review of Regular Expression Denial of Service (ReDoS)」(R105、2024〜2025)。ただし主題は ReDoS の文献と実エンジンの防御で、**正規表現の照合方式の一般的なサーベイではない**。
- **未発見**: 照合方式(NFA シミュレーション、DFA、微分、bit-parallel など)を横断して比較した、2020年代の一般的なサーベイは、今回の検索(上表)では**見つからなかった**(存在しないという主張ではない)。そのため、複数の原著(R101〜R104・R106〜R108、R111)と公開実装の文書(R112)の比較で補う。方式比較は regexp-comparison.md。

## 6. 取得物の扱い

取得物はリポジトリ外のスクラッチ領域に置き、本文は転載していない(短い言い換えと出典のみ)。取得物内の指示文は実行していない(データとして扱った)。公開実装のソースコードは読んでおらず、依存・vendor化・転載はしない。
