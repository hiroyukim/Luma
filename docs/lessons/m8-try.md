# M8: `try(expr)` のMIR(Errの早期returnへの下げ方)

## 解決する問題と理論用語
`try(expr)` は、`Result` を返す関数の中で「Okなら中身を取り出し、Errならその関数からErrを返す」糖衣構文(ADR 0019)。コンパイラの言葉では、**エラー伝播の脱糖(desugaring)**であり、制御フローは「関数の途中からの**早期return**」になる。MIRはCFG(基本ブロックと終端)なので、早期returnは `Return` 終端を持つ別のブロックとして表れる(ADR 0041)。
- **新しい命令は作らない**: `case e / in Ok(v) -> v / in Err(x) -> return Err(x)` と同じ形を、既存の `IsVariant`・`VariantField`・`NewVariant`・`branch`・`Return` で組み立てる。検証器・SSA構築・最適化器の分類表は変えずに効く。
- **評価順**: operandを**1回だけ**評価してから判定する。Errなら後続(右の式・以降の文)は評価されず、後ろのtrap(`try(f()) / 0` の `/ 0`)も起きない。Errで返る前の副作用は残る。
- **Errは作り直す**: `try` の結果型(Ok側)は関数の戻り型のOk側と違ってよい(`Result[Bool,E]` を `try` して `Result[Int,E]` を返す)ので、operandのErrをそのまま返さず、**関数の戻り型のErr**として `NewVariant` する。エラー型 `E` は完全一致(型検査のT021)。
- **途中の値は捨てる**: `Ok(a * 100 + try(f()))` の `a` は、MIRでは値(ValueId)なので、`Return` で関数のフレームごと捨てるだけでよい。ABIのスタックを巻き戻す(VMの `RETURN_UNWIND`)必要は、この経路には無い。

## 小さい入力例と変換前後
```
def quarter(n: Int): Result[Int, String]
  h = try(half(n))
  q = try(half(h))
  Ok(q)
end
```
`luma hir examples/mir_try.lm` は `local.set h` の下に `try : Int(t0)`(子はoperandの呼出し)を出す。`luma ir`(抜粋):
```
  bb0 (entry):
    v1 = call half#s0(v0) : Ref[Result[Int,String]]
    v2 = is_variant v1, Ok : Bool
    branch v2, bb2, bb1
  bb1:                                   # Err: 早期return
    v3 = variant_field v1, Err.0 : Ref[String]
    v4 = new_variant Err, v3 : Ref[Result[Int,String]]
    return v4
  bb2:                                   # Ok: 続行
    v5 = variant_field v1, Ok.0 : Int
    store h#s6, v5
```

## 理論とコードの対応
| 理論 | 場所 |
|---|---|
| 脱糖(`try` → 判定+早期return) | `HIR::Try`(`Lowering::Enums#lower_try`)、`MIR::Lowering::Variants#lower_try` |
| 早期return(関数の出口が複数ある CFG) | Err側のブロックの `Return` 終端。末尾の `Return` と合わせて関数に2本以上 |
| 判定の再利用(case と同じ) | `IsVariant`・`VariantField`・`NewVariant` |
| GCルート | 値環境(MIRインタプリタ)・隠しslot(バイトコード)。Errのpayloadは新しいErr値に入って呼び出し元へ返る |

## 実行コマンドと期待結果
```sh
ruby -Ilib bin/luma hir examples/mir_try.lm
ruby -Ilib bin/luma ir examples/mir_try.lm --ssa
ruby -Ilib bin/luma run examples/mir_try.lm                              # 256
ruby -Ilib bin/luma run examples/mir_try.lm --via opt-interp --gc-stress # 256
```
`quarter(12)` は3、`quarter(6)` は途中の `half(3)` がErr("odd3")になり -4、`quarter(3)` は最初の `half` がErrで -4。`3 * 100 + (-4) * 10 + (-4)` = 256。
意図的な失敗例: `defer` を含むプログラムは、この経路では引き続き `LUMA-H001`。`try` を `Result` を返さない関数に書くと、HIRの前の型検査で `LUMA-T019`。

## 実装の制約と、次に発展させる点
- 最適化器は、Okが静的に分かっても `IsVariant` を畳まない(ADR 0040の分類のまま)。`NewVariant` の直後の判定の畳み込みは、e-graph・値の性質に基づく別の単位で扱う。
- `defer` のMIR化(出口ごとの後始末。早期returnの出口が増えるので、本節の構造が土台になる)。
