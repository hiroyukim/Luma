# M5: `Map[K, V]`(挿入順の連想配列)

## 解決する問題と理論用語
キーから値を引く表を、**出力が決定的になる順序**で扱う。**連想配列**(map)は、キーの**等しさ**(equality)で値を検索する。ハッシュ表の走査順は実装依存になりやすいので、コンパイラのように「同じ入力から同じ出力」を求める仕事では、**挿入順**(insertion order)を言語の意味として固定する(セルフホスト仕様の草案 `docs/spec/self_hosting.md` 3節、根拠は ADR 0058 決定2、実装の判断は ADR 0061・暫定)。

## 小さい入力例と変換前後
```ruby
def main: Int
  m = Map[String, Int]()      # 空の Map。型引数つきの呼出しの形で、新しい構文は無い
  m.set("b", 1)
  m.set("a", 2)
  m.set("b", 9)               # 同じキーへの set は位置を変えない
  m.remove("a")               # => true
  m.set("a", 5)               # 削除してから再挿入すると末尾になる
  ks = m.keys()               # => ["b", "a"]  挿入順の新しい配列
  case m.get(ks[0])           # get は Option[V]。無いキーは None(trapにしない)
  in Some(v)
    v + m.len()               # 9 + 2 = 11
  in None
    0
  end
end
```
- `m.set(k, v): Unit`、`m.get(k): Option[V]`、`m.has(k): Bool`、`m.remove(k): Bool`(取り除けたら true)、`m.len(): Int`、`m.keys(): Array[K]`。
- **キーの等しさ**: `Int`・`Bool` は値、`String` は**内容**(同じ文字列でも別の割当てなら、内容が同じなら同じキー)。`Bytes`・構造体・配列・`Map` などは型検査が LUMA-T069 で拒否する(等しさを定義できないため。型パラメータ制約 #36 の決定後に広げる)。値 `V` は何でもよい(構造体・配列・別の `Map` も)。
- Mapは配列と同じく**参照で共有される可変の値**。`b = a` は同じMapを指す。

## 理論と実装の対応
| 理論・概念 | 実装 |
|---|---|
| 型の記法・空のMap・メソッドの検査 | `TypeChecker::Maps`(`Map[K, V]`、`Map[K, V]()`、T069・T024・T009・T001・T002・T044)、`Luma::Types.map_of`(記号 `:"Map[String,Int]"`) |
| 挿入順と、キーの等しさ | `Heap::Maps`。payload は Ruby の `Hash`(キーの代表 => [キー, 値])で、代表は String なら内容、Int・Bool なら値。上書きは位置を変えず、削除→再挿入は末尾 |
| 基準となる意味 | `Evaluator::Maps`(Ruby の `Hash`)。VM・`--gc-stress` のVMとの差分テストで比較 |
| GCのマーク | `Heap#references`。キーと値の両方のObjRefを辿るので、キーの文字列がMapからだけ参照されていても回収されない |
| 命令と実行前の検査 | `NEW_MAP`・`MAP_SET`・`MAP_GET`・`MAP_HAS`・`MAP_REMOVE`・`MAP_LEN`・`MAP_KEYS`(`VM::MapOps`、`Verifier::MapEffects`・`MapTable`)。`.lbc` は Map型表 `map_types` を持つ |

## 実行コマンドと期待結果
```sh
ruby -Ilib bin/luma run p.lm               # 上の例は 11
ruby -Ilib bin/luma run --gc-stress p.lm   # 同じ結果
ruby -Ilib bin/luma build p.lm -o p.lbc && ruby -Ilib bin/luma disasm p.lbc   # map_type 0: Map[String,Int]、NEW_MAP 0 ...
```
意図的な失敗例: `Map[Bytes, Int]()` と `def f(m: Map[Array[Int], Int])` は LUMA-T069、`Map[Int]()` は LUMA-T024、`m.set(1)` は LUMA-T009、`m.set("a", 1)`(キー型違い)は LUMA-T001、`m == m` は LUMA-T001、`m.values()` は LUMA-T002。

## 実装の制約と、次に発展させる点
- `luma ir` / `--via mir` は Map を使うと LUMA-H001(MIR対応は別Issue)。
- `Set`・`Map` のリテラル・2引数ブロックの走査・`values()` は未対応。走査は `keys()` と `get` で行う。任意の型のキーは型パラメータ制約(#36)の決定後。
- 実行結果として表示できるのは式モードの `Map[K, V]()` だけ(`main` は Int・Unit・Result を返す)。表示形式 `Map{k => v}` は暫定。
