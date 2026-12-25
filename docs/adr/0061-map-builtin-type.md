# ADR 0061: 組込みの `Map[K, V]`(Issue #52、ADR 0058 決定2の実装)

日付: 2026-12-25 / 状態: 承認済み(2026-12-25、luma-cycleが自動承認。ユーザー委任。ADR 0058 の案Aを実装する範囲の設計判断)。後から覆せる。

## 決定(ADR 0058 決定2の通り。新しい意味は足さない)
- 型 `Map[K, V]`、メソッド `set`・`get`・`has`・`remove`・`len`・`keys`、挿入順、削除→再挿入は末尾、同じキーへの `set` は位置を変えない。キーは `Int`・`String`・`Bool` だけ(`String` は内容で比較)。値は任意の型。参照で共有される可変の値。
- `get` が無いキーなら `None`(trapにしない)。`Map` 自体は新しいtrapを持たない。評価順は対象、引数の左から右(`Array` のメソッドと同じ)。

## 暫定判断(この ADR で決めたこと)
1. **空の `Map` の作り方は `Map[K, V]()`。** 新しい構文は足さない。既存の「型引数つき呼出し `f[T](...)`」(ADR 0016・0022)の形を使い、名前 `Map` の呼出しとして型検査が特別に扱う(`Array` の `[]` のように宣言の型注釈から要素型を借りる方式は取らない。式の中で型が閉じるので、引数・戻り値・フィールドの初期値でも書ける)。引数なし(T009)、ブロックなし(T044)、型引数はちょうど2個(T024)。`Map` はユーザー定義の関数名・構造体名・列挙型名にできない(T005。既存の予約型名と同じ扱い)。
2. **新しい診断code `LUMA-T069`**: `Map` のキー型が `Int`・`String`・`Bool` のどれでもない(`Bytes`・`Unit`・構造体・列挙型・`Array`・`Map` など)。Spanはキー型の記述。型注釈 `Map[K, V]` と `Map[K, V]()` のどちらでも同じ。ジェネリックな列挙型の雛形の検査中(型パラメータが仮の型)はキーを検査せず、具体的な型が決まった時点で検査する。型引数の個数違反は既存の T024、値型・キー型の未定義は T002。メソッドの規則違反は既存code(未知のメソッド T002、個数 T009、引数の型 T001、ブロック T044)。`Verifier` の Map型表の不正は既存の V014(配列型表と同じcode)。
3. **新しい命令を7つ足す(ADR 0015 の互換追加)。** `NEW_MAP`・`MAP_SET`・`MAP_GET`・`MAP_HAS`・`MAP_REMOVE`・`MAP_LEN`・`MAP_KEYS`。既存の命令では、キーの内容による検索・挿入順の保持・削除を表せず(`ARRAY_*` は添字の配列)、キーの等しさ(String は内容)はヒープの種別 `:map` が持つので、命令で表すのが最小。
   - `NEW_MAP`: オペランドは Map型表の添字(整数1個)。スタック: → Map。
   - `MAP_SET`: Map・キー・値 → `Unit`。型はキーが K、値が V。
   - `MAP_GET`: オペランドは列挙型表の添字。Map・キー → `Option[V]`(`ARRAY_POP` と同じ検査: 表の項目が `Option[V]` で変種が `Some(V)`・`None` の順)。
   - `MAP_HAS`・`MAP_REMOVE`: Map・キー → `Bool`。`MAP_LEN`: Map → `Int`。`MAP_KEYS`: Map → `Array[K]`(挿入順の新しい配列)。オペランドなし。
   - Verifier: Mapでない対象は V012、スタック不足は V003、オペランドの範囲外・形の不正は V002、Map型表の項目が不正(Map型でない・キー型が許可外・値型が未知)は V014。Mapは `==`/`!=` で比較できない(V012。構造体・配列と同じ)。
4. **`.lbc`: `format_version` は 1 のまま。** Map型表 `map_types`(文字列の列)を、Mapを使うプログラムにだけ書く。キーが無い文書は空の表として読む(後方互換。Mapを使わないプログラムの `.lbc` は従来と同じ内容)。新しいopcodeは旧い読込み側では未知opcodeとして拒否される(前方互換なし。ADR 0015「将来のバージョン互換は未決」のまま)。
5. **ヒープ: 新しい種別 `:map`。** payload は Ruby の `Hash`(キーの代表 => `[キー, 値]`)で挿入順を保つ。代表は String なら内容、Int・Bool なら値。GCのマークは payload のキーと値の両方のObjRefを辿る(キーの文字列だけが参照元でも回収されない)。同じキーへの `set` は最初のキーのObjRefを残す。論理バイト数は1項目2語。割当てを伴う命令(`MAP_GET` の `Some`、`MAP_KEYS` の配列)は、対象とキーを値スタックに残したまま割り当てる。
6. **評価器の値**: `Map` は Ruby の `Hash`(挿入順)。実行結果としては、式モードの `Map[K, V]()` のような式だけが返せる(`main` は Int・Unit・Result だけ)。CLIの表示は `Map{k => v, ...}`(暫定。型検査・仕様に表示の定めは無い)。
7. 名前 `Map` は型名として予約する(`Array`・`Option` と同じ)。既存のプログラム・標準ライブラリ・例に `Map` を使うものは無いことを確認した。

## 範囲外・制約
- MIR対応は範囲外。`Map` を使うプログラムは `luma ir` / `--via mir` で LUMA-H001 のまま(SH4の前に必要)。
- `Set`、`Map` のリテラル構文、2引数ブロックの走査、`values()`、任意の型のキー(#36 の決定後)、ジェネリックな構造体は足さない。
- 走査は `keys()` と `get` で行う。`keys()` は呼出し時点の写しで、後の変更は反映しない。
- 実装コストの注記: `remove` は Ruby の `Hash#delete`、`keys` は O(n)。性能の計測はしていない。

## 影響
- 変更: `types.rb`、`typecheck/{maps,instantiation,structs,expressions,arrays,generic_functions}.rb`、`type_checker.rb`、`heap.rb`・`heap/{maps,materialize}.rb`、`evaluator/{maps,arrays,statements}.rb`、`compiler/{maps,arrays,statements}.rb`、`compiler.rb`、`bytecode/program.rb`・`serializer/{encoder,decoder,tables}.rb`・`disassembler.rb`、`bytecode/verifier/{map_effects,map_table,structure,operands,struct_table,value_effects,effects}.rb`、`vm.rb`・`vm/{map_ops,value_ops}.rb`、`builtins.rb`、`cli/execution.rb`。`docs/diagnostics.md`、README、`docs/lessons/m5-maps.md`。
