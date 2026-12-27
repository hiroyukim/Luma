# 教材: SH3 の第4の縦スライス(ジェネリック関数の単相化と interface/impl のコンパイルを Luma で書く、Issue #79、ADR 0103)

## 解決する問題と理論用語
#77 までの C1 は、ジェネリック関数も interface/impl も「未対応」だった。この単位は、**単相化**(monomorphization)と**静的なメソッド解決**を足す。型パラメータの境界 `[T: Iface]` は、この単位の範囲外(ADR 0080。C1 は「未対応」と表示する)。

- **単相化**: `def id[T](x: T): T` は雛形。`id[Int](1)` が現れた時点で、型パラメータ `T` を `Int` に置き換えた普通の関数 `id[Int]` を1つ作る。同じ型引数は1つに共有する。コード生成以降はジェネリクスを知らない(関数が増えるだけ)。型引数は呼出しごとに明示する(推論なし)。
- **不透明な型パラメータ**: 型パラメータは無制約。宣言ごとに、`T` を「名前だけの不透明な型」(`TyParam`)にして本体を1度検査する。`x + y`・`x == y`・補間・メソッド呼出しは型エラー(T001)。使われなくても行い、結果(特殊化・列挙型・署名)は捨てる。
- **上限と多相再帰**: 特殊化は総数 256・深さ 8 まで。自分自身を `f[Array[T]]` のように別の型引数で呼ぶと、無限に増えるので T022。
- **interface/impl と静的な解決**: `impl Iface for Type` は明示的に書く。メソッドは、先頭に暗黙の `self` を足した通常の関数 `Type@Iface.method` へ下げて検査する。呼出し `x.m(a)` は、型 `Type` の実装を探して、その関数への `CALL`(引数は `x, a`)になる。動的な探索はしない。
- **適合検査**: impl は、インターフェースの全メソッドを過不足なく、同じ署名で持つ(T063 余分、T065 署名の違い、T064 不足)。
- **差分テスト・変異テスト**: C0 と C1 の `.lbc`・診断・終了コードを比べ、C1 にわざと誤りを入れて(69件)全件検出する(spec 8節)。

## 小さい入力例と変換前後
```
interface Shape
  def area: Int
end
struct Rect
  w: Int
  h: Int
end
impl Shape for Rect
  def area: Int
    self.w * self.h
  end
end
def twice[T](x: T): Array[T]
  [x, x]
end
def main: Int
  r = Rect.new(w: 3, h: 4)
  twice[Int](r.area()).len() + twice[Bool](true).len()
end
```
`luma disasm` で見ると、関数表は `main`・`Rect@Shape.area`・`twice[Int]`・`twice[Bool]` の順(普通の関数 → impl のメソッド → 特殊化。特殊化は検査した順)。`r.area()` は `CALL` で `Rect@Shape.area` を呼ぶ。C0 の出力とバイト一致する。

## どのクラス・メソッド・データ構造に対応するか
| 理論 | C1 | C0 |
|---|---|---|
| 単相化の状態(特殊化の表・検査待ち・現在の特殊化・型パラメータの束縛) | `compiler/mono.lm`(`Mono`・`FnInst`) | `@fn_instances`・`@fn_queue`・`@current_instance`・`@tparams` |
| 特殊化の作成・呼出し | `typecheck.lm` の `instantiate_function`・`check_generic_call`・`check_specialized_call` | `typecheck/specialization.rb` |
| 不透明な型パラメータでの本体の検査 | `validate_generic_body`、`TyParam`(`ty.lm`) | `generic_functions.rb` の `validate_generic_bodies`・`sandboxed` |
| interface/impl の登録・適合・メソッド解決 | `register_interfaces`・`check_impl_conformance`・`check_impl_call` | `typecheck/{interfaces,impls}.rb` |
| 関数表の順序 | `typed.lm` の `TFn`、`codegen.lm` の `compile_definitions` | `compiler.rb` の `typed.children` |
| 範囲の検査(境界は未対応) | `subset.lm`・`ast_access.lm`(`DefView.bounded`) | (境界を型検査する) |

## 実行コマンドと期待結果
```sh
ruby -Ilib bin/luma build examples/generics.lm -o /tmp/c0.lbc        # C0
ruby -Ilib bin/luma build compiler/main.lm -o c1.lbc                  # C1 を作る
ruby -Ilib bin/luma exec c1.lbc -- build examples/generics.lm -o /tmp/c1.lbc
cmp /tmp/c0.lbc /tmp/c1.lbc                                           # 一致
bundle exec ruby -Ilib:test test/integration/sh3_generics_diff_test.rb
bundle exec ruby -Ilib:test test/integration/sh3_generics_mutation_test.rb
```

## 意図的な失敗例
- `id(1)`(型引数を書かない): `LUMA-T024`(`function 'id' takes 1 type argument(s), got 0; write id[Type](...)`)。
- `def add[T](x: T, y: T): T x + y end`: `LUMA-T001`(`left operand must be Int, got T`)。呼ばれなくても出る。
- `def f[T](x: T): Int f[Array[T]]([x]) end`: `LUMA-T022`(多相再帰)。
- impl がメソッドを書き忘れる: `LUMA-T064`。署名が違う: `LUMA-T065`。同じメソッド名を2つのインターフェースが持つ型での呼出し: `LUMA-T066`。
- 境界つき `def f[T: Show](x: T)`: C0 は受理するが、C1 は `luma: build は C1 では未対応です(...: 境界つき型パラメータ f[T: Iface]。...)` と表示して終了コード2。

## 実装の制約と、次に発展させる点
- **境界 `[T: Iface]` の型検査・単相化は未対応**(`docs/selfhost/status.md` に既知の差として固定)。型引数の推論・ジェネリックな構造体・ジェネリックな利用者定義の enum・孤児規則の変更・既定メソッド・継承・複数境界は、仕様が未決または範囲外。
- 特殊化は 1 つあたり、C1 では約0.3〜0.5秒(Ruby 製 VM の上)。256 個の境界は、呼出しの後ろに型エラーを置いて、本体の検査・コード生成の前に止める。
- C1 のソース自身が `module`・Host の組込み・ジェネリックな enum・境界を使うので、**C0→C1→C2→C3 の固定点はまだできない**。
- 次: Loader・module(#78)、`defer`・`do` ブロック(#80)、境界つきジェネリクスの型検査・単相化(ユーザーの判断後)。
