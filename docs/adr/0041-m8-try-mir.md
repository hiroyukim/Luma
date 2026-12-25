# ADR 0041: `try(expr)` のMIR化 — Errの早期returnへの下げ方(Issue #38)

日付: 2026-12-25 / 状態: 承認済み(2026-12-25、luma-cycleが自動承認。ユーザー委任)。根拠は設計書3.4・3.6、第6節(MIR)、第7節(ルート)、第12節 M8・第13節(差分)、ADR 0019(`try` の意味)・0027・0039(`try` をH001のまま残した)・0040(分類表)。

## 範囲
HIR→MIR→(バイトコード→VM | MIRインタプリタ)の経路で `try(expr)` を扱う。これまで `LUMA-H001` だった。
- 範囲外(`LUMA-H001` のまま): `defer`・`do` ブロック・ジェネリクス・module/require など(別Issue)。
- 変えないもの: バイトコードVM・Verifier・`.lbc`・型検査(T019〜T021)・参照評価器・AST経路のコード生成(`RETURN_UNWIND` を使う)・`lib/luma/mir/egraph/`・最適化器の分類表・MIR検証器。**診断codeの追加は無い**(M017〜M019を予約したが使っていない)。

## 暫定判断(目立たせる)
### 1. HIR: 新しい節点 `Try(operand, return_type, type, span)`
ADR 0019の脱糖 `case e / in Ok(v) -> v / in Err(x) -> return Err(x)` は、HIR段階では展開せず、1つの節点で持つ(`Case` と `Return` に展開すると、束縛用のSymbolIdと、`Return` の位置(式の途中)の扱いをHIRが背負う)。
- `operand` はResult型の式、`type` はOkの中身の型、`return_type` は囲む関数の戻り型 `Result[_, E]`(MIRがErrを作り直す型)。`Span` は `try(...)` 全体(型検査のT019と同じ)。
- 案(不採用): `Case`+`Return`+隠しローカルへの脱糖。HIRのSymbolIdの採番と、腕の束縛の作法を共有する利点はあるが、評価順の説明が3節点に散る。`luma hir` で `try` が見えなくなるのも教材として弱いので不採用。
- 型検査はResultを返す関数の外とdo/deferの中を拒否済みなので、`return_type` は常にResult型。top-levelの式プログラムでは `try` はT019になりHIRに来ない。

### 2. MIR: 既存の命令だけで下げる(新しい命令・終端・検証規則は作らない)
```
  v1 = (operand)
  v2 = is_variant v1, Ok
  branch v2, ok_block, err_block        # Span: try全体
err_block:
  v3 = variant_field v1, Err.0
  v4 = new_variant Err, v3 : <関数の戻り型>
  return v4                              # Span: try全体
ok_block:
  v5 = variant_field v1, Ok.0            # この値がtry式の値
```
- operandは**1回だけ**評価する(ObjRefを `IsVariant`/`VariantField` が共有する。case の対象と同じ)。
- Errは、**関数の戻り型のErrとして作り直す**(VMの `NEW_VARIANT` と同じ。Okの型が違ってよいので、同じ値は返せない。エラー型は完全一致が型検査済み)。
- 合流点・隠しローカルは作らない。Err側は関数から出るので、Ok側のブロックがそのまま後続へ続く(phiは不要。変数は従来どおりSSA構築が扱う)。
- 式の途中の値(`a * 100 + try(f())` の `a`)は、MIRでは値(ValueId)でスタックが無いので、`Return` で捨てるだけでよい。バイトコード経路では、MIR→バイトコードの生成が値ごとの隠しslotを使う(ADR 0030)ので、`RETURN_UNWIND` を使わず普通の `RETURN` になる(MIRから作ったバイトコードは、値スタックに途中の値を残さない)。
- `lower_return` と違い、`Return` の後に捨てるブロックは作らない。`Return` の後は `ok_block` を開始して続ける(Ok側にだけ到達する)。
- 評価順: 左から右。`try` のoperandが先に評価され、Errなら後続(右の式・以降の文)は評価されない。Errで返る前の副作用は残る(評価器・VMと同じ)。後ろのtrapも起きない(Errが先に返る)。
- 型: `IsVariant` はBool。`VariantField` はpayloadの型(ErrはE、OkはT)。`NewVariant` は戻り型。`Return` の値型が関数の戻り型と一致する(既存のM008が検査する)。

### 3. 検証・最適化
新しい命令を作らないので、MIR検証器(M013・M016・M008)、SSA検証器、最適化器の分類表(`IsVariant`/`VariantField`/`NewVariant`・branch・return、ADR 0040)はそのまま効く。`VariantField` はtrapし得るので、最適化器は動かさない・消さない(ADR 0040)。Err側のブロックは `Return` で終わる終端なので、到達不能削除・分岐の畳み込みは、定数条件のときだけ働く(`Ok(...)` が静的に分かっても `IsVariant` は実行時の値の判定なので、この版では畳まない)。

### 4. GCルート
ADR 0039 第5節と同じ。`try` 固有の点: Errでの早期returnのとき、(a) operandの値(ObjRef)とそのpayloadは、`NewVariant` のpayloadとして新しいErr値へ入り、呼び出し元へ返る値としてルートになる(戻り値は呼び先のフレームを捨てて呼び出し元の値環境へ入れる間に割当てが無い。ADR 0039)。(b) 待機中の左オペランド(文字列など)は、返った後にフレームごと捨てられる。**フレームを捨てるまで**は値環境がルートなので、`NewVariant` の割当て中に回収されない。
バイトコード経路は、隠しslot(フレームのローカル)が値を保つ。VM・Verifierは変えない。

## 受け入れ条件との対応
| 受け入れ条件 | 満たし方 |
|---|---|
| HIR/MIRのlowering(IsVariant分岐+Errの早期return+Okのpayload取出し、評価順、戻り型との整合) | `HIR::Try`(`Lowering::Enums#lower_try`)、`MIR::Lowering::Variants#lower_try` |
| MIR検証器・SSA・最適化器 | 既存の検証器・分類表で通る(第3節)。`test/unit/mir_try_lowering_m8_test.rb` |
| `luma hir`/`luma ir`/`luma run --via ...` と差分テスト | `test/unit/mir_try_differential_m8_test.rb`、`test/integration/ir_try_cli_m8_test.rb`、`examples/mir_try.lm` |
| gc-stress・Err早期returnのルート漏れ | `test/unit/mir_try_gc_m8_test.rb` |
| 範囲外は `LUMA-H001` | `defer`・`do` は `mir_try_lowering_m8_test.rb`・`hir_enum_reject_m8_test.rb` |
| ADR・diagnostics | 本ADR、`docs/diagnostics.md`(H001の記述から `try` を除いた) |
| 教材 | `docs/lessons/m8-try.md` |

## 未実装・制約
- `defer` ほか、H001の残り(別Issue)。
- 最適化器は `IsVariant` の結果を、`NewVariant` から静的に畳まない(ADR 0040のまま。e-graph・性質に基づく畳み込みは別の単位)。
- `luma run` の既定は従来のAST→バイトコード経路(`RETURN_UNWIND`)のまま(ADR 0027)。MIR経路のバイトコードは普通の `RETURN` を使う。
- 性能は未測定。

## 影響
- 追加: `HIR::Try`、`lib/luma/hir/lowering_enums.rb`・`lib/luma/hir/printer_enums.rb`・`lib/luma/mir/lowering_enums.rb` の `try`、`examples/mir_try.lm`、`docs/lessons/m8-try.md`、テスト。
- 変更: `HIR::Lowering`(`@return_type`)、README・`docs/diagnostics.md`。既存のH001拒否テスト(`try`)は、受け入れ条件の変更として、MIR化後の検査へ置き換えた。
