# M8: interface と impl をMIRまで運ぶ(ADR 0050、暫定)

## 解決する問題
`interface`/`impl` とメソッド呼出し `value.name(args)` を、AST経路と同じ結果で、HIR・MIR・最適化・VMまで通す。理論用語では「静的ディスパッチ(static dispatch)」と「脱糖(desugaring)」。実行時に実装を探さず、型から呼出し先が1つに決まるので、メソッドは通常の関数になる。

## 小さい入力例と変換前後
`examples/mir_interface.lm`(抜粋)。

```
impl Shape for Rect
  def area: Int
    self.w * self.h
  end
end
... r.area() ...
```

1. 型検査(ADR 0026): `impl` のメソッドを、先頭に `self` を足した関数 `Rect@Shape.area(self: Rect)` へ下げる。`r.area()` は `Rect@Shape.area(r)` という通常の `Call` になる。
2. HIR/MIR: `interface`・`impl` の宣言は載せない。下げた関数が普通の関数として関数表に並ぶ。`@` と `.` は識別子に使えないので、利用者の関数と名前が衝突しない。

```sh
ruby -Ilib bin/luma hir examples/mir_interface.lm
ruby -Ilib bin/luma ir examples/mir_interface.lm --opt
ruby -Ilib bin/luma run examples/mir_interface.lm --via opt
```

期待結果(抜粋)。`self` は第1仮引数で、型は対象の型(`Ref[Rect]`)。

```
function Rect@Shape.area#s1(self#s6: Ref[Rect]) -> Int(t0)
call Rect@Shape.scale#s2 : Int(t0) [653,663)
66
```

## 理論とコードの対応
| 理論 | クラス・メソッド |
|---|---|
| 静的ディスパッチ・脱糖 | `Luma::Interfaces.lower`(impl→関数)、`Luma::TypeChecker::Impls#check_impl_call`(呼出し→`Call`) |
| 宣言の読み飛ばし | `Luma::HIR::Lowering::Statements#reject_unsupported_items` |
| 暗黙の第1引数 `self` | 通常のローカル(`HIR::Local`)。構造体・列挙型の `Ref` として型表に載る |

## 意図的な失敗例
`Bytes` を使うメソッドは、HIR/MIRがBytesを持たないので `LUMA-H001` になる。

```sh
ruby -Ilib bin/luma hir examples/interfaces.lm   # Reader/Writer契約(Bytes)。終了コード2、LUMA-H001
```

## 実装の制約と、次に発展させる点
- 解決は静的のみ。インターフェースを型として受ける関数・型パラメータ制約(#36)は未決で、実装するときは動的な方式(vtable・辞書渡し・単相化)を先にADRで決める(ADR 0051)。
- 既定メソッド・継承(#37)、`Bytes` のMIR化、構造体のフィールド書込み(#33)は未対応。
- 使われないimplの関数も下げる(到達可能性による削減はしない)。
