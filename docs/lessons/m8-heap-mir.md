# M8: ヒープ値(文字列)のMIRとGCルート

## 解決する問題と理論用語
MIRのこれまでの値は、`Int`/`Bool`/`Unit` という**即値**だけだった。文字列は大きさが変わり、複数の変数から指せる**ヒープ値**で、実行時は自作ヒープの**ObjRef**(オブジェクトへの参照)になる(設計書7節、ADR 0014)。MIRにヒープ値を入れるときに決めることは3つある(ADR 0030)。
- **参照型と即値型の区別**: MIRの型 `Ref[String]` は「ObjRefを指す値」。`Int` と同じ値のように足したり比べたりできないよう、型で分ける。取り違えは検証器が **LUMA-M013** で拒否する。
- **ヒープ命令**: 割当てをする命令(`new_string`・`concat`・`to_s`)と、中身を読んで即値を返す命令(`str_measure`)。最適化器は、命令の種類ごとの**副作用の分類表**(`may_trap`/`reads_state`/`writes_state`/`io`/`allocates`)で、消してよいかを決める。
- **GCルート**: 回収器が「生きている」と見なす出発点。ルートに無い参照は、割当ての前の回収で消える。**ルート漏れ**(使う途中の値がルートに無い)は、`DanglingRef`(回収済みの参照を使った実装バグ)になる。

## 小さい入力例と変換前後
```ruby
def main: Int
  a = "ab"
  t = "#{a}#{1}"
  bytesize(t)
end
```
`luma ir`(可変ローカル。抜粋): 文字列は `new_string`、`#{1}` は `to_s`、連結は `concat`。型は `Ref[String]`。
```
    v0 = new_string "ab" : Ref[String]
    store a#s1, v0
    v2 = load a#s1 : Ref[String]
    v3 = const 1 : Int
    v4 = to_s v3 : Ref[String]
    v5 = concat v2, v4 : Ref[String]
    ...
    v8 = str_measure bytesize v7 : Int
```
`luma ir --opt`: 使われない `const ()` だけが消え、`new_string`・`to_s`・`concat`・`str_measure` は結果が使われるので残る。使われない文字列を作るだけの文は、ログ付きで消える(割当てはtrapせず、不変で同一性を観察できないため。ADR 0030 第4節)。ただし、その中の `1 / z` のような除算は消えず、trapも残る(`Call` も消えない)。

## 理論とクラス・メソッドの対応
| 概念 | 場所 |
|---|---|
| 参照型 `Ref[String]` と即値の区別 | `HIR::TypeTable#heap_ref?` / `#display_name`(`String = t4`) |
| 文字列リテラル・補間・組込み | HIR: `Const`(String)/`Interp`/`BuiltinCall`。MIR: `NewString`/`Concat`/`ToS`/`StrMeasure`(`lib/luma/mir.rb`) |
| 左から右の評価順 | `MIR::Lowering::HeapValues#lower_interp`(部分を1つずつ評価してから `Concat`) |
| 型検証(M013・M008) | `MIR::Verifier::TypeChecks#check_heap_types` |
| 副作用の分類表 | `MIR::Optimizer::Effects::TABLE`(`DeadCode`・`ConstFold` が参照) |
| バイトコードへの下げ方 | `MIR::BytecodeGen#generate_heap_operation`(`CONST`/`CONCAT n`/`TO_S`/`STR_*`) |
| MIRインタプリタのルート | `MIR::Interpreter#each_gc_root`(全フレームの値環境とローカル)と `Interpreter::HeapOps` |
| バイトコード経路のルート | 値ごとの隠しslot=フレームのローカル。VMの `each_gc_root` がすでに数える |

### GCルートの考え方
- MIRインタプリタ: 値は定義した時点で**値環境**に入り、値環境は実行中のフレームの一部としてルートになる。補間 `"#{"ab"}#{"cd"}"` の `"ab"` は、`"cd"` を割り当てる時点でまだどの変数にも入っていないが、値環境にあるので回収されない。回収は「割当ての前」に行うので、割り当てたばかりのオブジェクトも安全。
- 関数呼出し: 引数は呼出し元の値環境に残り、呼び先のローカルにも入る。戻り値は、呼び先のフレームを捨ててから呼出し元の値環境へ入れるまでの間に割当てが無いので漏れない。
- Hostの一時値: 今のMIR命令はHostを呼ばない。将来は `Heap#with_temp_roots` の間に結果を値環境へ入れる(ADR 0030 第5節)。

## 実行コマンドと期待結果
```sh
ruby -Ilib bin/luma hir examples/mir_string.lm                       # types: ... t4=Ref[String]、interp・builtin ノード
ruby -Ilib bin/luma ir examples/mir_string.lm --ssa                  # Ref[String] のphi(ifの合流)
ruby -Ilib bin/luma run examples/mir_string.lm --via mir             # 35027(AST経路と同じ)
ruby -Ilib bin/luma run examples/mir_string.lm --via mir-interp --gc-stress --gc-stats
```
最後のコマンドは、同じ `35027` を標準出力に、`gc: allocations=N collections=N ...`(`--gc-stress` なので割当てごとに回収)を標準エラーに出す。`bytesize`(UTF-8のバイト数)と `scalar_count`(Unicodeスカラー値の数)の差が、日本語のテキストで見える。

意図的な失敗例:
- `b = to_bytes("a")` は `LUMA-H001`(Bytesは未対応)。`luma hir`・`luma ir`・`luma run --via mir` が同じ診断を出し、終了コード2。
- `"#{1 / z}"` で `z = 0` は、全経路で同じ `LUMA-R001`(Span は `1 / z`)でtrapし、終了コード1。
- 壊したMIR(`Concat` の部分に `Int`、`Const` に `Ref[String]` 型など)は `LUMA-M013`。`test/unit/mir_string_verifier_m8_test.rb` に例がある。

## 実装の制約と次に発展させる点
- 型表は固定(`String` のみ)。配列・構造体では、型構築子 `Ref[T]` と動的な型表が要る(ADR 0030 案B)。
- ルートは保守的(値環境全体)。生存解析で使い終わった値を外す精密なルートは、配列など大きい値のときに検討する。
- 可変ヒープ(配列の要素書込み)では、分類表の `reads_state`/`writes_state` を使った順序の保存が必要になる。
- `Bytes`・Hostを使う組込み・割当ての共通部分式除去・文字列定数の畳み込みは未対応。
