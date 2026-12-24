# Diagnostic code一覧

codeは安定識別子。意味を変えず、廃止しても再利用しない。命名はIssue #6の暫定案に従う(ADR 0002・0003・0004)。

| code | 区分 | 意味 |
|---|---|---|
| LUMA-L001 | 字句 | 字句エラー(Lexer) |
| LUMA-L002 | 字句 | 字句エラー(Lexer) |
| LUMA-P001 | 構文 | 構文エラー(Parser) |
| LUMA-P002 | 構文 | 構文エラー(Parser) |
| LUMA-P003 | 構文 | 構文エラー(Parser) |
| LUMA-R001 | 実行時trap | ゼロ除算(`/` と `%`) |
| LUMA-V001 | Verifier | 未知のopcode |
| LUMA-V002 | Verifier | オペランド不正(定数表の範囲外、必要なオペランドが無い、不要なオペランドがある) |
| LUMA-V003 | Verifier | スタック不足 |
| LUMA-V004 | Verifier | HALT時の最終値が1個でない |
| LUMA-V005 | Verifier | HALTで終わらない、またはHALT後に命令がある |
| LUMA-V006 | Verifier | spans表と命令列の長さが違う |
| LUMA-P004 | 構文 | `if`/`while`/`def` を閉じる `end` が無い(ADR 0009) |
| LUMA-P005 | 構文 | 期待したトークンが無い(名前・`:`・型・`=`・文区切り)(ADR 0009) |
| LUMA-P006 | 構文 | 置けない位置の `def`、または `def` の後のトップレベルの `def` 以外(ADR 0009) |
| LUMA-P007 | 構文 | 比較演算子の連鎖(`a < b < c`)。比較は非結合(ADR 0005・0009) |

L・Pの個別の意味は `lib/luma/lexer.rb`・`lib/luma/parser.rb` のメッセージが正。ここでは区分のみ示す。
重大度はerror。診断はstderr、終了コードはコンパイル・検証不正2、trap 1。
