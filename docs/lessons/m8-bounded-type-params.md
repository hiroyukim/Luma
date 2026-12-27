# M8: 境界つき型パラメータ `[T: Iface]` の型検査と単相化(Issue #74、ADR 0087 暫定)

## 解決する問題
ジェネリックな関数 `def f[T](x: T)` の本体では、`T` は不透明で、メソッドを呼べない(`LUMA-T001`)。「`T` は `Shape` を実装する型だけ」と宣言すれば、本体で `Shape` のメソッドを呼べる。理論用語では「境界つき多相(bounded polymorphism)」「型クラス制約」に近い。Luma は動的ディスパッチを持たないので、単相化で `T` を具体型に置き換え、呼出しを具体型の impl メソッドへ静的に解決する(ADR 0026)。

## 小さい入力例と変換前後
`test/integration/bounded_type_params_cli_test.rb` の `EXAMPLE_TEXT`(抜粋。`.lm` ファイルにしないのは、`test/**/*.lm` と `examples/**/*.lm` を C0/C1 の差分テストが全件読み、C1 が境界を未対応のため)。同じ内容を `prog.lm` に書けば試せる。

```
def double_area[T: Shape](x: T): Int
  x.area() * 2
end
... double_area[Rect](Rect.new(w: 2, h: 3)) ...
```

1. 宣言ごとの検査: `T` を「境界 `Shape` を持つ不透明な型」にして本体を一度検査する(使われなくても行い、結果は捨てる)。`x.area()` は `Shape` のシグネチャで検査する。`x.perimeter()` や `x + 1` は `LUMA-T001`。
2. 呼出し `double_area[Rect](...)` で、`Rect` が `Shape` を `impl` しているかを調べる(無ければ `LUMA-T071`)。
3. 単相化: 実体 `double_area[Rect]` を `T = Rect` で検査し直す。`x.area()` は `Rect@Shape.area(x)` という通常の `Call` になる。以降(HIR・MIR・バイトコード・VM・`.lbc`)は境界を知らない。

```sh
ruby -Ilib bin/luma run prog.lm            # 18
ruby -Ilib bin/luma run prog.lm --via opt --gc-stress   # 18
ruby -Ilib bin/luma hir prog.lm   # function double_area[Rect]... の中に call Rect@Shape.area
```

## どのクラス・メソッドに対応するか
| 理論 | 実装 |
|---|---|
| 境界の検査(未定義・インターフェースでない) | `TypeChecker::GenericFunctions#check_bounds`(`LUMA-T060`) |
| 不透明な `T` の境界 | `@opaque_bounds`(`with_opaque_bounds`)と `Impls#check_bounded_call`(境界にないメソッドは `LUMA-T001`) |
| 型引数が境界を満たすか | `Specialization#check_bounds_satisfied`(`LUMA-T071`、呼出し全体のSpan) |
| 静的な解決 | 実体の検査で、具体型の `Impls#check_impl_call` が `Type@Iface.method` を引く |
| 上限 | 既存の `MAX_FUNCTION_INSTANCES = 256`・`MAX_INSTANTIATION_DEPTH = 8`(`LUMA-T022`) |

## 意図的な失敗例
```
def f[T: Shape](x: T): Int
  x.perimeter()     # LUMA-T001: 境界 Shape にないメソッド
end
f[Int](1)           # LUMA-T071: Int は Shape を impl していない
def g[T: Nope](x: T): Int   # LUMA-T060: Nope はインターフェースではない
```

## 実装の制約と次に発展させる点
- 境界は型パラメータごとに1つ。型引数は明示する(推論なし)。複数境界・推論・ジェネリックな構造体(`BufReader[R]`)・組込み型への impl(孤児規則)は、ADR 0080 の未決のまま。
- 実体の検査は具体型で行うので、具体型が同名のメソッドを持つ2つのインターフェースを実装していると、境界のメソッドでも `LUMA-T066`(曖昧)になる(ADR 0087)。
- C1 の Parser は境界の構文を読む(Issue #83、ADR 0089)。C1 の型検査・単相化は未対応(SH3)。
