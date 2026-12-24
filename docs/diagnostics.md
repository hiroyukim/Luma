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
| LUMA-V002 | Verifier | オペランド不正(定数表・ローカルslot・関数表の範囲外、必要なオペランドが無い、不要なオペランドがある) |
| LUMA-V003 | Verifier | スタック不足(関数内のRETURNで値が無い場合を含む) |
| LUMA-V004 | Verifier | HALT/RETURN時の最終値が1個でない |
| LUMA-V005 | Verifier | HALTで終わらない、HALT後に命令がある、または関数がRETURNせずに末尾を越える |
| LUMA-V006 | Verifier | spans表と命令列の長さが違う |
| LUMA-R002 | 実行時trap | 再帰の深さ上限(1000フレーム、`main` を含む)超過。位置は上限に達した呼出し式(ADR 0008・0011) |
| LUMA-V007 | Verifier | 分岐先が同じ関数の命令でない(範囲外・負数・整数でない・オペランド無し)(ADR 0011) |
| LUMA-V008 | Verifier | 分岐の合流でスタックの高さまたは型が一致しない |
| LUMA-V009 | Verifier | 未初期化の可能性があるローカルの読み出し |
| LUMA-V010 | Verifier | CALLの引数個数が関数の引数の数と違う |
| LUMA-V011 | Verifier | 関数表の不正、関数内のHALT、入口コードのRETURN、`top_locals` の不正 |
| LUMA-V012 | Verifier | 命令のオペランドの型が合わない(条件がBoolでない、戻り値の型違い、CALL引数の型違い) |
| LUMA-P004 | 構文 | `if`/`while`/`def` を閉じる `end` が無い(ADR 0009) |
| LUMA-P005 | 構文 | 期待したトークンが無い(名前・`:`・型・`=`・文区切り)(ADR 0009) |
| LUMA-P006 | 構文 | 置けない位置の `def`、または `def` の後のトップレベルの `def` 以外(ADR 0009) |
| LUMA-P007 | 構文 | 比較演算子の連鎖(`a < b < c`)。比較は非結合(ADR 0005・0009) |
| LUMA-T001 | 型検査 | 型の不一致(演算のオペランド、代入の初期値、引数)(ADR 0008・0010) |
| LUMA-T002 | 型検査 | 未定義の変数・関数・型名 |
| LUMA-T003 | 型検査 | 未初期化の読み出し(全到達経路で代入されていない) |
| LUMA-T004 | 型検査 | 再代入での型変更 |
| LUMA-T005 | 型検査 | 同一領域での再宣言(変数、引数、関数) |
| LUMA-T006 | 型検査 | `if`/`elsif`/`while` の条件が `Bool` でない |
| LUMA-T007 | 型検査 | 戻り型の不一致、または全到達経路で値を返さない |
| LUMA-T008 | 型検査 | `if` と `else` の型の不一致、または `else` の無い `if` の本体が `Unit` でない |
| LUMA-T009 | 型検査 | 引数の数の不一致 |
| LUMA-T010 | 型検査 | 予約(未使用。`Unit` を値として使う位置の誤用。M4では該当する文法がない) |
| LUMA-T011 | 型検査 | 予約(未使用。単相化の上限超過、ADR 0006。ジェネリクスはM4の範囲外) |
| LUMA-T012 | 型検査 | `main` が無い、引数がある、または戻り型が `Int` でない(`run` のエントリ検査、ADR 0011) |

L・Pの個別の意味は `lib/luma/lexer.rb`・`lib/luma/parser.rb` のメッセージが正。ここでは区分のみ示す。
重大度はerror。診断はstderr、終了コードはコンパイル・検証不正2、trap 1。
