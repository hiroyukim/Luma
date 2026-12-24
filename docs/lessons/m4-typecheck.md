# M4: 型検査

## 解く問題
構文が通っても、`1 + true` や、`if` の片方でしか代入していない変数の読み出しは意味を持たない。実行前に拒否する。型は `Int`/`Bool`/`Unit`、ローカルの型は最初の代入から推論し、関数の引数と戻り値は注釈を使う。

## 小さい入力と変換
```
def f(c: Bool): Int
  if c
    x = 1
  end
  x
end
```
`x` の読み出しは、`c` が偽の経路で未代入なので `LUMA-T003`。`else` で `x = 2` を代入すれば通る。

型付きASTは `TypeChecker#check` が返す `TypedNode`(元ASTノード、型、子)。元ASTは変更しない。

## 理論用語と実装の対応
- 型環境: `@vars`(名前から型)。型の再代入は `LUMA-T004`。
- 確実な代入(definite assignment): `@flow` の集合。`if` は両分岐の積集合、`while` の本体は持ち越さない。→ `TypeChecker#check_if`、`#check_while`、`#join`。
- 全経路return: 本体の型が戻り型と両立すること。`return` で終わる分岐は `:Never`(どの型とも両立)。`while` の後に式が無い関数は `LUMA-T007`。
- 関数シグネチャ: 本体より先に集めるので、再帰と前方参照が通る。→ `#collect_signatures`。

## 実行と期待結果
```sh
ruby --disable-gems -Ilib bin/luma run bad.lm   # 例: def main: Int ⏎ true ⏎ end
# bad.lm:2:3: error[LUMA-T007]: ... (stderr、終了コード2)
```
意図的な失敗例: `1 + true`(T001)、`x = 1; x = true`(T004)、`if 1`(T006)、`f(1, 2)`(T009)。一覧は `docs/diagnostics.md`。

## 制約と発展
最初の診断で止まる(複数診断の収集は未対応)。`main` の検査と実行は #13。文字列・配列・ジェネリクスは範囲外。暫定判断は ADR 0010。
