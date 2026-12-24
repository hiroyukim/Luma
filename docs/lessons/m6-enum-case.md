# M6(最初の単位): 列挙型と case/in

## 解決する問題と理論用語
「いくつかの形のうちどれか」を表す値を、型で表す。**列挙型**(代数的データ型の和: sum type)は、コンストラクタ(変種)ごとに異なる数・型の引数を持てる。`case` は値の変種を調べ、その腕の中だけで引数に名前を付ける(**パターンマッチ**)。**網羅性検査**は、すべての変種が腕で扱われること(または `else` があること)をコンパイル時に確かめ、`case` が「どの腕にも当たらない」状態になるのを防ぐ。仕様の根拠は設計書3.4・3.6、決めた細部は ADR 0016(診断codeと規則)・ADR 0018(構文・表現・命令)。

この単位は、ユーザー定義の列挙型と `case/in` までを実装する。`Option[T]`・`Result[T,E]`(ジェネリクスが要る)と `try(expr)` は後続の単位で、ここでは未対応(`enum Option[T]` は構文エラー LUMA-P005)。

## 小さい入力例と変換前後
```ruby
enum Shape
  Circle(Int)
  Rect(Int, Int)
  Empty
end

def area(s: Shape): Int
  case s
  in Circle(r)
    3 * r * r
  in Rect(w, h)
    w * h
  in Empty
    0
  end
end
```
`ruby -Ilib bin/luma ast examples/enums.lm` の木(抜粋): `EnumDef(Shape, [VariantDecl(Circle, Int), ...])`、`Case(Var(s), CaseArm(Pattern(Circle, Binding(r)), Block(...)), ...)`。

`area` のバイトコード(`--trace` や `disasm` で見える)の流れ。

```
LOAD_LOCAL 0              ; 引数 s を
STORE_LOCAL 1             ; 隠しslot(case の対象)へ
LOAD_LOCAL 1; IS_VARIANT 0,0; JUMP_IF_FALSE next   ; Circle か?
LOAD_LOCAL 1; GET_VARIANT_FIELD 0,0,0; STORE_LOCAL 2   ; r に束縛(新しいslot)
... 本体 ...; JUMP end
next: 次の腕(Rect)を同様に...
最後の腕: 判定を省く(型検査が網羅を保証済み)
```
`--trace` の値スタックには `[Circle(2)]` `[Rect(3, 4)]` のように列挙型の値が見える。

## 理論と実装の対応
| 理論・概念 | 実装 |
|---|---|
| 列挙型の宣言・`case/in` の構文 | `Parser::Enums`、`AST::EnumDef`/`VariantDecl`/`Case`/`CaseArm`/`Pattern`/`Binding`(`lib/luma/ast/enums.rb`) |
| 公称型・コンストラクタの型 | `TypeChecker::Enums`(型は名前のシンボル `:Shape`。コンストラクタ名は全体で一意) |
| 網羅性検査(T016)・重複(T017)・不一致(T018) | `TypeChecker::Cases`、`TypeChecker::Patterns` |
| 束縛のスコープと警告(W001/W002) | `Patterns#with_bindings`(腕の間だけ束縛し、終わったら元に戻す)、`TypeChecker#warnings` |
| 列挙型表と3つの命令 | `Bytecode::EnumType`、`NEW_VARIANT [e,v]`・`IS_VARIANT [e,v]`・`GET_VARIANT_FIELD [e,v,j]` |
| case のコード生成 | `Compiler::Enums#emit_case`(対象を隠しslotへ、腕を上から判定、束縛は新しいslot) |
| 実行時の値 | ヒープの `:enum` オブジェクト(`Heap::Enums`)。結果へ戻すときは `Luma::EnumValue` |
| 実行前の安全検査 | `Verifier::EnumTable`(V015)、`Verifier::EnumEffects`(命令の型) |
| 基準となる意味 | `Evaluator::Enums#eval_case`。VM(通常・GC stress)との差分テストで値とtrapを比較 |

## 実行コマンドと期待結果
```sh
ruby -Ilib bin/luma run examples/enums.lm            # => 27 (12 + 12 + 3)
ruby -Ilib bin/luma run --trace examples/enums.lm    # NEW_VARIANT / IS_VARIANT / GET_VARIANT_FIELD を含むtrace
ruby -Ilib bin/luma build examples/enums.lm -o enums.lbc && ruby -Ilib bin/luma disasm enums.lbc
```

意図的な失敗例。

```
case s の in Empty を消す            # LUMA-T016 非網羅(不足するコンストラクタ名を表示)
in Circle(a) の後に in Circle(b)     # LUMA-T017 重複した腕
in Triangle(x) / in Rect(w)          # LUMA-T018 未知のコンストラクタ / 引数の個数違い
in _                                 # LUMA-P005 `_` は引数の位置だけ。何にでも当たる腕は else
in Circle(Rect(1, 2))                # LUMA-P005 入れ子のパターンは初版に無い
Circle(1, 2)                         # LUMA-T009 引数の個数
Circle = 1                           # LUMA-T005 コンストラクタ名は変数に使えない
r = 5 の後に in Circle(r)             # 警告 LUMA-W001(実行は続く。外側の r は書き換わらない)
全変種を網羅した後に else             # 警告 LUMA-W002
```
手書きのバイトコードで `IS_VARIANT` に別の型の値を渡すと、Verifierが LUMA-V012 で実行前に拒否する。検証を通っても、別のコンストラクタの引数を読む列(コンパイラは出さない)はVMが trap LUMA-R004 にする。

## 実装の制約と次に発展させる点
- 未対応: `Option[T]`/`Result[T,E]`(ジェネリクスが必要)、`try(expr)`、列挙型の比較・表示変換(`#{}`)、入れ子のパターン、リテラルのパターン、`case` の複数診断(最初の診断で止まる)。
- 型パラメータ制約・インターフェース関連は ADR 0016 で未決のため手を付けていない。
- 次の単位は `Option`/`Result` の型適用(単相化の上限と診断 T022/T023 付き)と、`try` の脱糖。`try(expr)` は「`case expr` で `Ok(v)` なら v、`Err(e)` なら `return Err(e)`」に展開できる。この教材には脱糖前後を、`try` の単位で追記する。
