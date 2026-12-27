# 教材: SH3 の第3の縦スライス(構造体・列挙型・case/in・Option/Result・try のコンパイルを Luma で書く、Issue #77、ADR 0100)

## 解決する問題と理論用語
#76 までの C1 は、Int・Bool・Unit・文字列・Bytes・配列・Map の `build` だけだった。この単位は、**代数的データ型**(構造体=積、列挙型=和)と**パターンマッチ**、**Result の伝播**を足す。

- **宣言表**: 構造体・列挙型・コンストラクタは、本体より先に集めて表にする(`compiler/decls.lm`)。コンストラクタ名は全プログラムで1つの名前空間(`LUMA-T005`)。
- **期待される型**(bidirectional): `None` や `Ok(1)` は単体では型が決まらない。型注釈・戻り値型・引数の型を「期待される型」として `check_expr(st, node, expected)` に渡して決める。決まらなければ `LUMA-T026`。
- **網羅性**: `case/in` は全変種を覆うか `else` が要る(T016)。同じ変種の2つ目は到達不能(T017)。
- **`try`**: `try(expr)` は `Result` の `Err` なら呼出し元へ早期リターンし、`Ok` なら中身を値にする。バイトコードでは `RETURN_UNWIND`。
- **差分テスト・変異テスト**: C0 と C1 の `.lbc`・診断・終了コードを比べ、C1 にわざと誤りを入れて(84件)全件検出する(spec 8節)。

## 小さい入力例と変換前後
```
enum Shape
  Circle(Int)
  Rect(Int, Int)
end
def area(s: Shape): Int
  case s
  in Circle(r)
    r * r * 3
  in Rect(w, h)
    w * h
  end
end
def main: Int
  area(Rect(3, 4))
end
```
`luma disasm` で見ると、`NEW_VARIANT [列挙型の添字, 変種の添字]` でコンストラクタを作り、`IS_VARIANT [列挙型, 変種]` で分岐し、`GET_VARIANT_FIELD [列挙型, 変種, 位置]` で束縛に取り出す(C0 の出力とバイト一致)。

## どのクラス・メソッド・データ構造に対応するか
| 理論 | C1 | C0 |
|---|---|---|
| 宣言表 | `compiler/decls.lm`(`Decls`・`CtorRef`) | `typecheck/` の宣言の登録 |
| 期待される型 | `typecheck.lm` の `check_expr(st, node, expected)`・`check_ctor_*` | `typecheck/expressions.rb` |
| case/in | `check_case`・`check_arm`・`emit_case`・`emit_variant_test` | `typecheck/`・`compiler/` |
| try | `check_try`・`emit_try` | 同上 |
| 構造体・列挙型表の書出し | `lbc.lm`(`structs_json`・`enums_json`) | `bytecode/serializer.rb` |

## 実行コマンドと期待結果
```sh
ruby -Ilib bin/luma build examples/enums.lm -o /tmp/c0.lbc          # C0
ruby -Ilib bin/luma build compiler/main.lm -o c1.lbc                 # C1 を作る(手順は docs/selfhost/status.md)
ruby -Ilib bin/luma exec c1.lbc -- build examples/enums.lm -o /tmp/c1.lbc
cmp /tmp/c0.lbc /tmp/c1.lbc                                          # 一致
bundle exec ruby -Ilib:test test/integration/sh3_struct_enum_diff_test.rb
bundle exec ruby -Ilib:test test/integration/sh3_struct_enum_mutation_test.rb
```

## 意図的な失敗例
- `case s` で `Rect` を書き忘れる: `LUMA-T016`(網羅されていない)。C0 と C1 で同じ位置・文言。
- `x: Option[Int] = None` でなく `x = None`: `LUMA-T026`。
- ジェネリックな `enum Box[T]`: C1 は「未対応」と表示して終了コード2(成功を装わない)。

## 実装の制約と、次に発展させる点
- ジェネリックな利用者定義の enum・`module`・`require`・`interface`・`impl`・`defer`・`do` ブロック・ジェネリック関数・Host の組込みは未対応。C1 自身のソースがそれらを使うので、**C0→C1→C2→C3 の固定点はまだできない**。
- C1 の Verifier は新しい命令・表を未対応として扱い、`build` は検証せずに `.lbc` を書く(ADR 0100 決定5。C0 の `verify` が受理することをテストで確かめる)。
- 次: Loader・module(#78)、境界つきジェネリクスの型検査・単相化(#79)、Verifier の対応命令の拡張。
