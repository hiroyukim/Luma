# ADR 0047: module/require のMIR化(Issue #43)

日付: 2026-12-25 / 状態: 承認済み(2026-12-25、luma-cycleが自動承認。ユーザー委任)。根拠は設計書9節(静的require)・12節(M7/M8)、ADR 0023・0024・0027。設計書とADRが定めない細部は、最小で保守的に置いた暫定判断で、見直してよい。

## 範囲
Issue #43 の受け入れ条件(平坦な関数表としてのHIR化、位置の保持、`luma run --via` の差分テスト、Std::IO/FSの範囲)。他のH001拒否項目、バイトコード・Verifier・.lbcの命令追加、e-graphは含めない。診断codeの追加も不要だった(M023〜M025、V022〜V023は未使用)。

## 決定(暫定)
1. **新しい下げ処理を作らない。** ADR 0023の通り、Resolverが `module` の関数を `App::f` というトップレベルの関数へ平らにし、ADR 0024の通り、Loaderがrequireを依存先の項目へ展開する。型検査の出力(TypedNode)はすでに「moduleもrequireも無い、平坦な関数の並び」なので、HIR::Loweringはそのまま受け取れる。HIRの関数名は `Geo::sum` のような修飾名(表示・格納だけの名前で、意味は持たない)で、入口は従来どおりトップレベルの `main`(module内の `main` は入口にならない)。
2. 平坦化の順序は、Loaderの展開順(依存先が先、入口が後)と、各ファイル内のmoduleの宣言順。HIRの関数表・SymbolIdはこの順に採番される。
3. **Spanはファイル単位で保つ。** Spanは `source_id` を持ち、HIRの式・関数のspanはそのまま運ばれる。`luma hir` の表示だけが `[start,end)` で `source_id` を落としていたので、入口以外のファイル(`source_id != 0`)のspanは `#1[41,46)` のようにファイル番号を前置する。入口だけのプログラムの表示は変えない。診断(H001を含む)はCLIが `source_id` でファイルを選ぶ(ADR 0024第6節)。
4. **標準ライブラリ(Std::IO / Std::FS)は範囲外。** `stdlib/io.lm`・`fs.lm` は `host_write_line`・`host_read_text` など組込みのHost関数を呼ぶ。HIR/MIRはHostを使う組込みを持たないので、読み込んだ時点で、その呼出しがH001になる(Spanは `stdlib/io.lm` などのライブラリのファイル)。範囲を広げる(MIRにHost呼出し命令を足す)にはVM・Verifier・.lbcの変更が要り、別ADRで根拠を示す。
5. **使われない関数も下げる。** HIRは読み込んだすべての関数を下げる。そのため、`require "std/io"` するだけで(`puts` を呼ばなくても)H001になる。到達可能な関数だけを下げる最適化は、この範囲では入れない。
6. 循環requireはLoaderがMIR化の前にT050で拒否する(従来どおり)。ジェネリック関数・インターフェースを含むmoduleは、それぞれの項目のH001のまま。

## 未決のまま残る点
- Std::IO/FSのMIR対応(Host呼出しの命令と、その効果・trap・GCルートの扱い)。
- 到達可能な関数だけを下げるか(上記5)。
- `luma ir` のMIR表示にはspanが無いので、ファイル番号の表示は無い(HIRの表示だけ)。

## 影響
- 変更は `lib/luma/hir/printer.rb` のspan表示1か所だけ。テストと教材(`docs/lessons/m8-modules.md`)を足した。
