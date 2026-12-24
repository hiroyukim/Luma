# M6(最初の単位): 列挙型と case/in

## 解決する問題と理論用語
「いくつかの形のうちどれか」を表す値を、型で表す。**列挙型**(代数的データ型の和: sum type)は、コンストラクタ(変種)ごとに異なる数・型の引数を持てる。`case` は値の変種を調べ、その腕の中だけで引数に名前を付ける(**パターンマッチ**)。**網羅性検査**は、すべての変種が腕で扱われること(または `else` があること)をコンパイル時に確かめ、`case` が「どの腕にも当たらない」状態になるのを防ぐ。仕様の根拠は設計書3.4・3.6、決めた細部は ADR 0016(診断codeと規則)・ADR 0018(構文・表現・命令)。

この教材の前半は、ユーザー定義の列挙型と `case/in`。後半(「Option・Result・最小のジェネリクス・try」)に、`Option[T]`・`Result[T,E]`、型パラメータの単相化、`try(expr)` の脱糖を置く(ADR 0019)。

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
- 未対応: 列挙型の比較・表示変換(`#{}`)、入れ子のパターン、リテラルのパターン、`case` の複数診断(最初の診断で止まる)。
- 型パラメータ制約・インターフェース関連は ADR 0016 で未決のため手を付けていない。
- `Option`/`Result`・単相化・`try` は、次の節。

# Option・Result・最小のジェネリクス・try(Issue #16 の2番目の単位)

## 解決する問題と理論用語
「値が無いかもしれない」(`Option`)と「失敗するかもしれない」(`Result`)を、nullや例外ではなく、列挙型で表す。どちらも中身の型が変わるので、型パラメータを持つ列挙型 `Option[T]`・`Result[T,E]` になる。**単相化**(monomorphization)は、`Option[Int]` と `Option[Bool]` を、それぞれ別の具体的な列挙型へコンパイル時に展開する方法で、実行時にジェネリクスを持ち込まない。展開が無限に続かないよう、多相再帰の拒否(LUMA-T022)と上限(32個、同じ T022)、型パラメータ4個の上限(LUMA-T023)を設ける。**`try(expr)`** は、`Result` の `Err` を呼出し元へ伝える糖衣構文で、`case` と `return` に脱糖できる。根拠は設計書3.4・3.6・235行、決めた細部は ADR 0016・0019。

## 小さい入力例と変換前後
```ruby
def positive(n: Int): Result[Int, String]
  if n > 0
    Ok(n)
  else
    Err("no")
  end
end

def f(n: Int): Result[Int, String]
  x = try(positive(n))     # Ok なら中身。Err ならこの関数から Err を返す
  Ok(x + 1)
end
```
`try` の**脱糖前後**(値としては同じ)。

```ruby
# 糖衣構文               # 脱糖
x = try(positive(n))    x = case positive(n)
                        in Ok(v)
                          v
                        in Err(e)
                          return Err(e)
                        end
```
エラー型は完全一致が必要で(`Result[Int, String]` の関数の中で、`Result[Int, Bool]` を `try` するとLUMA-T021)、暗黙の変換はしない。`Ok` の型は違ってよい(`Result[Bool, String]` の関数の中で `Result[Int, String]` を `try` できる)。

None の型は、式だけでは決まらない。**期待される型**(型注釈・関数の引数型や戻り型・構造体のフィールド型)から決める。
```ruby
y: Option[Int] = None      # 宣言の型から Option[Int]
f(None)                    # f の引数の型から
x = None                   # LUMA-T026: 型を決められない
x = Some(3)                # 引数から Option[Int]
```

## 理論とコードの対応
| 理論 | 実装 |
|---|---|
| 型の雛形(`enum Name[T]`) | `TypeChecker::Generics`(`Template`)。`Generics::PRELUDE` が `Option`・`Result` を同じASTで持つ |
| 単相化(具体的な型を1つ作る) | `TypeChecker::Instantiation#instantiate`。具体的な型は `:"Option[Int]"` / `:"Result[Int,String]"`(`Types.applied` / `Types.split`) |
| 上限と診断 | `Generics::MAX_PARAMS`(T023)、`MAX_INSTANCES` と `check_polymorphic_recursion`(T022) |
| 型パラメータの決定 | `TypeChecker::Inference`(期待される型 → 引数の型の突き合わせ)。決まらなければ T026 |
| `try` の型規則 | `TypeChecker::Try`(T019: `Result` を返す関数の外、T021: エラー型の不一致) |
| `try` の脱糖(コード生成) | `Compiler::Enums#emit_try`。`IS_VARIANT Ok` で分岐し、Errは戻り型の `Err` を `NEW_VARIANT` で作り直して `RETURN_UNWIND` |
| 式の途中からの早期return | 命令 `RETURN_UNWIND`(`VM#unwind_return`、`Verifier::Effects#check_unwind`) |

## 実行コマンドと期待結果
```sh
ruby -Ilib bin/luma run examples/result.lm                       # 42
ruby -Ilib bin/luma build examples/result.lm -o /tmp/r.lbc
ruby -Ilib bin/luma disasm /tmp/r.lbc                            # enum Result[Int,String](Ok(Int), Err(String)) など
ruby -Ilib bin/luma ast examples/result.lm --json                # type: Try のノード
```
`f` の `try` 部分の逆アセンブル(抜粋)。Errの腕は、戻り型の `Err` を作り直してから `RETURN_UNWIND`。

```
0014 STORE_LOCAL 1          ; positive(n) の結果を隠しslotへ
0016 IS_VARIANT 0,0         ; Ok か
0017 JUMP_IF_FALSE 21
0019 GET_VARIANT_FIELD 0,0,0   ; Ok の中身
0020 JUMP 25
0022 GET_VARIANT_FIELD 0,1,0   ; Err の中身
0023 NEW_VARIANT 0,1           ; 戻り型 Result の Err を作る
0024 RETURN_UNWIND             ; 途中の値を捨てて関数から戻る
0025 STORE_LOCAL 2          ; x = (Okの中身)
```
`1 + try(g())` のように、式の途中に値が積まれた位置からでも、`RETURN_UNWIND` が戻り値より下の値を捨てるので、スタックが壊れない。通常の `RETURN` は「値スタックにちょうど1個」という規則のまま。

意図的な失敗例。
```
def f: Int / try(g())                  # LUMA-T019 Result を返す関数の外
Result[Int, Bool] の関数で try(Result[Int, String]) # LUMA-T021 エラー型の不一致
try(5)                                 # LUMA-T001 Result でない
x = None / x = Ok(1) / x = Err("e")    # LUMA-T026 型を決められない
x: Option[Int, Int] = None / x: Option # LUMA-T024 型引数の個数
enum Big[A, B, C, D, E]                # LUMA-T023 型パラメータが5個
enum Nest[T] ... Wrap(Nest[Array[T]])  # LUMA-T022 多相再帰
g(1)?                                  # LUMA-L002 末尾 ? は演算子ではない
```

## 実装の制約と次に発展させる点
- ジェネリックな関数(`def f[T]`)と型適用 `f[Int](x)`(ADR 0016 第1節の添字との区別を含む)、型パラメータ制約、インターフェース関連は未対応。
- `do` ブロックが無いので、`try` の `do` ブロック内の拒否(T020)はまだ出ない。M7の `do ... end` と同時に実装する。
- `Option`/`Result` の比較・`#{}`・メソッド(`map` など)、`Result` を返す `main`(M7)、`None[Int]` の明示は未対応。
- 式の途中の明示的 `return` は、まだ検証を通らない(LUMA-V004)。`try` だけが `RETURN_UNWIND` を使う。
