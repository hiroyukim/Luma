# ADR 0106: 可変状態の方針(構造体のフィールド書込みと `Ref[T]`)の案(Issue #91)

日付: 2026-12-28 / 状態: **承認済み(2026-12-29 にユーザーが承認。決定は「案1(不変 + `with`)を維持し、案3a(`Std::Ref`)を足す」のみ。案2(可変フィールド)は採らない。未決2〜6は未決のまま残る。`docs/spec/` の更新は、ユーザーの指示まで行わない)**。 根拠: ADR 0079(構造体は不変。更新は `with`)・0080・0059(Array の `len`・`pop`)・0100・0103 決定10(C1 の「1要素の Array のセル」)、`docs/spec/self_hosting.md` 10節の未決1、`docs/spec/compiler_blueprint.md` 3.4節・250行(`may_trap / reads_state / writes_state / io`)・259行(Heap)・310行(タスクへ送れる値)、CLAUDE.md 第7節。関連 Issue: #33(`with` の構文)、#89・#91〜#99(vi 風エディタ)、#90(VM 高速化)。

## 1. 問題
ADR 0079 で、構造体のフィールドは書き込めない。vi 風エディタ(M12)は、バッファ・カーソル・モードという状態を、キー入力ごとに更新する。書き方と、VM・GC の負荷が論点になる。C1 の実装(ADR 0103 決定10)も、置き換える欄を1要素の `Array` に入れる回避策をすでに使っている。

## 2. 確認した事実
- 構造体は、ヒープ上の `fields` が固定の値で、変数・引数は ObjRef(参照)を持つ(設計書259行)。代入しても複製されない。
- `Array` は可変: `push`・`set`・`pop`(ADR 0059)。MIR に `ArraySet` があり、`writes_state` として扱われる。
- 構造体の更新命令は、HIR・MIR・バイトコードのどれにも無い。`.lbc` の `format_version` は必須(設計書240行)。
- ジェネリック関数は C0・C1 で動く(#79)。ジェネリックな構造体 `struct Name[T]` は #92 で未実装。
- 測定していない: 編集1回あたりの割当て量・VM の時間・GC の負荷。以下に数値は書かない。測定は #90 で行う。

## 3. 比べる案

### 案1: 不変 + `with` のみ(ADR 0079 の現状)
状態は不変の構造体。更新は新しい構造体を作って返す。行は `Array[String]` を、書換えず、コピーして作り直す(#93 の `insert`・`remove_at` を非破壊にする場合)。

```
struct Cursor
  row: Int
  col: Int
end
struct Buffer
  lines: Array[String]
  cursor: Cursor
end

def insert_char(b: Buffer, ch: String): Buffer
  line = b.lines[b.cursor.row]
  new_line = Std::String.insert(line, b.cursor.col, ch)   # 新しい String
  new_lines = Std::Array.replace(b.lines, b.cursor.row, new_line)  # 全体をコピー
  b.with(lines: new_lines, cursor: b.cursor.with(col: b.cursor.col + 1))
end

def move_right(b: Buffer): Buffer
  b.with(cursor: b.cursor.with(col: b.cursor.col + 1))
end

# undo: 古い Buffer の値を残すだけ(共有しても壊れない)
def edit(h: History, b: Buffer, key: Key): Editor
  Editor(buffer: apply(b, key), undo: h.undo.push(b))   # push も作り直し、または Array のセル
end
```

- 型検査・Verifier・`.lbc`・MIR・C1: 変更なし。`with` の脱糖(#33)だけが追加(`FieldGet` の列と `NewStruct`)。C1 は、構造体を不変として実装済み(SH3)なので、そのまま。
- 差分テスト: 値の同一性に意味がないので、参照評価器・VM・`--via mir|ssa|opt`・`--gc-stress` の比較が素直。
- 長所: 別名・タスク間共有の問題が無い。undo が、古い値を残すだけで済む(ただし古い `Array` を誰も書換えない規約が前提)。短所: 1キーごとに、`Buffer`・`Cursor`・行の `String`・行の `Array`(要素数ぶんのコピー)を割当てる。古い値は GC の対象になる。大きいファイルで、行数に比例したコピーが毎キーで起きる。**これが実用速度に収まるかは未測定**(#90 の bench に「1文字挿入×N回」を足して測る)。
- 軽減策(案1の範囲内): 行ごとに分けた2段(行の配列を小さい塊に分ける)、ギャップバッファを `Array[String]` ではなく、カーソル前後の2つのスタックで持つ。いずれも Luma のプログラムで書ける。

### 案2: 構造体の可変フィールド(`mut` など)
構文の例: `struct Buffer; mut lines: Array[String]; mut cursor: Cursor; end` と `b.cursor = c`。または `b.cursor.col += 1`。

```
def insert_char(b: Buffer, ch: String)    # 戻り値なしで状態を直接更新
  line = b.lines[b.cursor.row]
  b.lines.set(b.cursor.row, Std::String.insert(line, b.cursor.col, ch))
  b.cursor.col = b.cursor.col + 1
end
def undo(b: Buffer, h: History)
  s = h.pop()          # 保存した複製
  b.lines = s.lines
  b.cursor = s.cursor
end
```

- **別名の問題が中心**: 構造体は ObjRef なので、`a = b; a.x = 1` で `b` も変わる。Issue の「所有者1つ、別名なし」を守るには、(a) 代入・引数渡しで複製する(コピー意味。大きい構造体で高い)、(b) 所有・移動の検査を型検査に入れる(大きい新機能。教材の範囲を超える)、(c) 別名を許し、規則を文書にする(Ruby 風。`with` の「元の値は変わらない」と衝突し、CLAUDE.md 第6節が警戒する意味の持ち込みに近い)のどれかを決める必要がある。
- 型検査: `mut` の有無の検査、書込み先が `mut` の構造体かの検査、診断(code)の追加。読み出し専用の引数(`ref`)を設けるかは未決。
- MIR/SSA: `FieldSet` 命令を足す。`writes_state` とし、`FieldGet` との順序を保つ。最適化(CSE・コピー伝播・DCE・e-graph)は、構造体のフィールド読出しを純粋とみなせなくなる(今は不変なので、読出しの共通化が自由)。評価順・副作用・trap を保つ規則と、ADR 0035・0036 の効果の記述の見直しが要る。
- バイトコード・VM・Verifier・`.lbc`: 命令 `STRUCT_SET` を足し、Verifier に型・フィールド番号・スタックの検査を足す。`format_version` を上げる(ADR が要る)。
- GC: 書込みで、古い世代から新しい世代へ参照が生まれるわけではない(世代別でない)ので、書込みバリアは今は不要。ただしタスクの並行 GC・増分 GC を将来入れるなら再検討になる。ルートは変わらない。
- C1 の移植: C1 は構造体を不変として実装済み。可変フィールドを足すと、C0・C1 の両方の型検査・コード生成・Verifier と、差分テストの入力を作り直す。セル回避策(ADR 0103 決定10)は、書き直せるようになる。
- タスク(CLAUDE.md 第7節): 可変の構造体はタスクへ送れない、または送るときに複製する(設計書310行「対応する配列・構造体に制限」の複製を前提)。M10 より前は、「タスク間では不可」と明記できる。

### 案3: 明示的な `Ref[T]`(セル)。Array/Map の要素更新を入れ物に使う案を含む
構造体は不変のまま。変わる状態だけを、`Ref[T]` に入れる。実装は、(3a) 標準ライブラリで1要素の `Array[T]` を包む(`new`・`get`・`set`)、(3b) 専用の型にする(命令を足す)、の2つ。

```
require "std/ref"
struct Editor
  lines: Ref[Array[String]]    # 構造体は不変、中身は書換え可能
  cursor: Ref[Cursor]
end

def insert_char(e: Editor, ch: String)
  c = Std::Ref.get(e.cursor)
  ls = Std::Ref.get(e.lines)
  ls.set(c.row, Std::String.insert(ls[c.row], c.col, ch))   # Array の要素更新
  Std::Ref.set(e.cursor, c.with(col: c.col + 1))
end
def undo(e: Editor, h: Ref[Array[Snapshot]])
  # Snapshot は不変の (lines のコピー, cursor)。h は Ref で、pop は Array の pop
  ...
end
```

- 3a は、VM・Verifier・`.lbc`・MIR・GC を変えない(`Array` の `set`・`get` と同じ。#79 のジェネリック関数で `def get[T](r: Array[T]): T` と書ける。専用の型にするには #92 が要るが、1要素 Array を直接使うなら不要)。型検査は `Ref[T]` を `Array[T]` の別名にするか、別型にするか(別名なら誤用を防げない)で変わる。
- 3b は、`REF_NEW`・`REF_GET`・`REF_SET` の3命令・Verifier・`format_version`・MIR の `writes_state`、C0・C1 の両方の変更が必要。案2より小さいが、3a で足りるなら不要。
- 別名: `Ref` は値として共有される(同じ入れ物を複数の変数が持てる)。これは意図された動作で、「書込みができるのは `Ref` だけ」と型に表れる(読む側がどこで状態が変わるか分かる)。構造体自体は不変なので、`with` の意味と衝突しない。
- 最適化: `Ref` の読出しは、`ArrayGet` と同じ扱い(trap し得る・`reads_state`)。構造体の `FieldGet` は純粋のまま。
- タスク: `Ref` は、タスクへ送れない(設計書310行の送れる型に含めない)。M10 の前に、「`Ref` を含む値は spawn の引数・結果にできない」と型検査で拒否する規則を決める(診断 code は実装時に決める)。`Array` は設計書310行で複製して送れるので、1要素 Array の `Ref` を3aで作ると、複製されて黙って別物になる。これを避けるには、3aの `Ref` を別型にする必要がある(推奨に関わる)。
- C1: セル回避策(ADR 0103 決定10)の `Array` を、`Ref` に置き換えるだけで、C1 の見た目が改善する。C1 の言語機能の追加は不要(3a)。

## 4. 比較(要約)

| 観点 | 案1 不変 + `with` | 案2 可変フィールド | 案3a 1要素 Array の `Ref` | 案3b 専用 `Ref` |
|---|---|---|---|---|
| 型検査 | 変更なし(`with` は #33) | `mut`・書込みの検査、別名の規則 | 別型にするなら小さい検査 | `Ref[T]` の型規則 |
| VM・Verifier・`.lbc` | なし | 命令・Verifier・`format_version` | なし | 3命令・`format_version` |
| MIR 最適化 | 純粋なまま | `FieldSet`・読出しが純粋でなくなる | なし(`ArraySet` を流用) | `writes_state` 命令を足す |
| GC | 割当てが増える(未測定) | 割当ては減る | 同左 | 同左 |
| タスク | 問題なし | 複製または不可 | 不可と明記(別型が前提) | 不可と明記 |
| C1 | 実装済み | C0・C1 の両方を改修 | 小(回避策の置換) | 中 |
| エディタの書きやすさ | `with` の入れ子が冗長 | 最も書きやすい | 中 | 中 |
| undo | 値を残すだけ | 複製が要る | スナップショットは不変値 | 同左 |

## 5. 決定(2026-12-29 にユーザーが承認した。以下の1〜3が決定。6節の未決1は解決、2〜6は未決のまま)
1. **今は案1を維持し、案3a を足す**。構造体は不変のまま(ADR 0079 を覆さない)。書き換える状態は `Std::Ref`(標準ライブラリ、Luma 製、1要素の Array を包むが**別の型**にする)に入れる。VM・Verifier・`.lbc` を変えず、`format_version` も上げない。undo は、不変の `Snapshot` 値を `Array` に積む(初版は #98 のスナップショット方式)。
2. **案2(可変フィールド)は、今は採らない**。別名の規則(複製・所有検査・文書化)の決定が大きく、最適化・Verifier・`.lbc`・C0/C1 の全部に及ぶ。エディタの要求が、案1+案3a で満たせないと測定(#90 の bench。1文字挿入×N回、行数 100/1000/10000)で示されたときに、再検討する。M10 の前に決めるべきなのは、「可変の値はタスク間では不可」の1点だけ。
3. **M10 までの規則**: `Ref` を含む値は、タスクの引数・結果・チャネルに使えない(型検査で拒否)。

## 6. 未決(ユーザーの決定が必要。推測で実装しない)
1. 推奨(案1+案3a)でよいか。案2 を前倒しするか。測定(#90)を先にするか。
2. **`with` の構文(#33。ADR 0079 の未決1〜6を引き継ぐ)**: `p.with(x: 1)` か `p with x: 1` か、ソフトキーワードか予約語か、入れ子の更新(`b.with(cursor: b.cursor.with(col: 1))`)の糖衣、ラベルの順序、診断 code。エディタの入れ子の更新が冗長になるので、糖衣(パス指定の更新など)が要るかを、#33 の案づくりで決める。
3. `Std::Ref` を、(a) 専用の別型にする(型検査の追加が要る。#92 のジェネリックな構造体 `struct Ref[T]` を使えるなら、構造体の1フィールドを持つ型として実装できるが、フィールド書込みが無いので、中身の更新は Array 経由になる)、(b) 組込みの型にする、のどちらか。#92 への依存の有無に関わる。
4. `Ref` の等価比較(中身か同一性か)と、`==` を許すか。
5. M10 の `Ref` の扱い(拒否のままか、将来の所有つきの送信か)。設計書310行の送れる型の表の更新。
6. 更新の割当てが自作 GC に与える負荷(ADR 0079 の未決6)。#90 の測定が前提。

## 7. 決定後に起票する実装 Issue(案)
- 案1+案3a が決まった場合: (1)#33 の `with`、(2)`Std::Ref`(別型、タスク間の拒否の診断)、(3)エディタの bench を #90 に追加、(4)C1 のセル回避策の `Ref` への置換(任意)。
- 案2 が決まった場合: 別名の規則の ADR、構文・型検査、HIR・MIR(`FieldSet`・効果)、バイトコード・Verifier・`format_version`、C1 の移植、差分テスト。

## 8. 実行しなかった検証・限界
- 性能・メモリの数値は測定していない。表の「未測定」は、推測の結論を含まない。
- 疑似コードは、設計の説明用で、現行の C0・C1 で動くとは確認していない(`with`・`Ref`・`Std::String.insert`・`Std::Array.replace` は未実装または未確定)。
