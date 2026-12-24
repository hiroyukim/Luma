# M7: インターフェース interface / impl

## 解決する問題と理論用語
`Reader` のように「`read` というメソッドを持つ」という**契約**だけを書き、複数の型がそれぞれ実装したい。この契約が**インターフェース(interface)**、型ごとの実装が **impl** である。Luma は次の方針で、教材として単純に保つ(ADR 0016 第3節・ADR 0026)。
- **明示的実装(nominal)**: `impl Reader for File` と書いた型だけが Reader を実装する。同じ名前のメソッドを偶然持っていても、**構造的な一致では満たさない**。
- **静的解決(static dispatch)**: `file.read(8)` がどの実装かは、`file` の静的な型だけで決まる。実行時の型検索(vtable・動的ディスパッチ)は無い。
- 型とインターフェースの組ごとに impl は1つ。`self` は暗黙の第1引数。

仕様の根拠は設計書3.6節・9節(Reader/Writerの目標契約)・12節(M7)、決めた細部は ADR 0026(暫定)。

## 小さい入力例と変換前後
```ruby
interface Shape
  def area: Int
  def scale(k: Int): Int
end

struct Rect
  w: Int
  h: Int
end

impl Shape for Rect
  def area: Int
    self.w * self.h
  end
  def scale(k: Int): Int
    self.area() * k
  end
end

def main: Int
  r = Rect.new(w: 3, h: 4)
  r.area() + r.scale(2)        # 12 + 24 = 36
end
```
`luma ast` では次の形になる(`interface` の各行は本体を持たない `Sig`、`impl` の各メソッドは本体のある `Def`)。
```
Interface(Shape, [Sig(area, [], Int), Sig(scale, [Param(k, Int)], Int)])
Impl(Shape, Rect, [Def(area, [], Int, ...), Def(scale, [Param(k, Int)], Int, ...)])
```
型検査は impl のメソッドを、**暗黙の `self` を先頭に足した通常の関数**に下げる(**lowering**)。

| 書いたもの | 下げた後(型検査・VMが見る形) |
|---|---|
| `impl Shape for Rect` の `def area: Int` | `def Rect@Shape.area(self: Rect): Int` |
| `r.scale(2)` | `Rect@Shape.scale(r, 2)`(通常の `CALL`) |

`luma build` → `luma disasm` では `function Rect@Shape.area(Rect): Int` のように現れる。新しい命令は無い。

## 理論がどのクラス・メソッド・データ構造に対応するか
| 理論 | 実装 |
|---|---|
| 字句 | `Lexer::KEYWORDS` の `interface`・`impl`(`for` は `impl X` の直後だけで読む識別子) |
| 構文 | `Parser::Interfaces#parse_interface`・`#parse_signature`・`#parse_impl` |
| 抽象構文 | `AST::InterfaceDef`・`AST::MethodSig`・`AST::ImplDef` |
| 契約の表(trait table) | `TypeChecker::Interfaces`: インターフェース表 `@interfaces`(名前 → メソッドの署名)、実装の組 `@impls`、型のメソッド表 `@methods`(型 → メソッド名 → 下げた関数) |
| 明示的実装・一致検査 | `TypeChecker::Impls#check_impl_conformance`: 過不足(T063・T064)と署名(T065) |
| 静的解決 | `TypeChecker::Impls#check_impl_call`: 静的な型でメソッド表を引き、`Call` に置き換える |
| 下げ(lowering) | `Luma::Interfaces.lower`(型検査と参照評価器が共有) |
| 参照評価器 | `Evaluator#call_method`: 値の型名とメソッド名で、下げた関数を呼ぶ |

### Reader/Writer 契約(設計書9節)
`examples/interfaces.lm` は、目標契約をそのまま interface に書く。`IoError` は利用者の列挙型(標準の `IoError` は #25)。
```ruby
interface Reader
  def read(max: Int): Result[Option[Bytes], IoError]   # None が EOF、Some が読めたバイト列
end
interface Writer
  def write(bytes: Bytes): Result[Int, IoError]        # 書けたバイト数(部分書込みを許す)
end
```
1つの型(例の `Pipe`)が Reader と Writer の両方を実装できる。`Source` は `left` が 0 なら `Ok(None)`(EOF)、`Sink` は `limit` までしか書かず、受け付けた量を返す(部分書込み)。「進捗0を無限反復しない」`write_all` のような合成は、型パラメータ制約が決まってから(下の「次に発展させる点」)。

## 実行コマンド、期待結果、意図的な失敗例
```sh
ruby -Ilib bin/luma tokens examples/interfaces.lm   # INTERFACE / IMPL が現れる
ruby -Ilib bin/luma ast examples/interfaces.lm      # Interface(...) と Impl(...)
ruby -Ilib bin/luma run examples/interfaces.lm      # 2122
```
意図的な失敗(それぞれ `luma run` で終了コード2):
- メソッドの不足: `impl Shape for Rect` に `area` だけを書く → `error[LUMA-T064]: impl of 'Shape' for 'Rect' lacks method(s): scale`(Spanは `impl` 全体)
- 署名の不一致: `def area: Bool` と書く → `error[LUMA-T065]`(Spanはそのメソッド)
- 余分なメソッド: インターフェースに無い `def volume: Int` → `error[LUMA-T063]`
- 構造的一致では満たさない: `impl` を書かずに `rect.area()` → `error[LUMA-T001]`(実装を持たない型のメソッド呼出し)
- インターフェースを型にする: `def f(x: Shape): Int` → `error[LUMA-T067]`

## 実装の制約と、次に発展させる点
- **型パラメータ制約が未決**(ADR 0016): `def copy[R: Reader](r: R)` のような、「Reader を実装する型なら何でも受ける」関数は書けない。インターフェースは型としても使えない(T067)ので、いまは具体型に対するメソッド呼出しだけ。
- 既定メソッド・インターフェース同士の継承も未決で、M7では持たない。
- 孤児規則は暫定: impl できる型は、プログラムで宣言した構造体と型パラメータなしの列挙型だけ(T061)。`Array[T]`・`Option`・`String` などへの実装は、制約の決定と合わせて見直す。
- メソッドはブロックと型パラメータを受けない。
- 静的解決なので、複数の型を1つの変数に入れて実行時に切り替える(動的ディスパッチ、trait object)ことはできない。それが要るなら、列挙型と `case/in` で型を並べる。
