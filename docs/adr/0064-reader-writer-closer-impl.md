# ADR 0064: Reader・Writer・Closer の実装と契約テストの方式(Issue #56、ADR 0056 決定3〜6の実装)

日付: 2026-12-25 / 状態: 承認済み(2026-12-25、luma-cycleが自動承認。ユーザー委任。ADR 0056 決定3〜6を実装する範囲の設計判断)。後から覆せる。

## 決定(ADR 0056 の通り。新しい組込み・構文・診断codeは足さない)
- `stdlib/io.lm` に `interface Reader`(`read(max: Int): Result[Option[Bytes], IoError]`)、`interface Writer`(`write(bytes: Bytes): Result[Int, IoError]`)、`interface Closer`(`close(): Result[Unit, IoError]`)を宣言する。`require "std/io"` で読み込む。契約(`max <= 0` は `Err(InvalidInput)`、`None` は EOF で EOF の後も `None`、部分成功の後の失敗は保留、`write` は 0〜長さ、`close` の2回目は `Err(Closed)`)は、インターフェースの前のコメントと教材に書く。
- コンパイラ・VM・Verifier・`.lbc` は変更しない(ADR 0026 の静的な下げのまま)。

## 暫定判断(後から変えられる)
1. **契約テストの方式: 具体型ごとに同じケース表を適用する。** インターフェース名は型として使えない(T067)ので、`def check(r: Reader)` は書けない。そこで `test/io_contract_programs.rb` のケース表(データ・失敗位置・呼出し列・期待)を、具体型名 `%T` を置き換えたプログラムへ展開して、型ごとに実行する。ケース表は**実装に依らない契約**だけを検査する(1回の読み・書きの粒度は実装が決める。`drain` は1回の read が 1〜max バイトであることを検査して連結する)。適用する具体型は、stdlib の `MemReader`(1回の最大バイト数を100と1の2通り)・`MemWriter`(room を 100・2・0 の3通り)と、テスト内で stdlib と独立に書いた `TestReader`・`TestWriter`・`TestHandle`。型パラメータ制約(#36)が入ったら、1つの関数で任意の実装を検査する形へ移す。
2. **`write_all`・`read_all`・`close_quietly` は具体型専用。** Reader/Writer を型として受けられない(ADR 0056 が #36 待ちとした)ので、`Std::Mem.write_all(w: MemWriter, ...)`・`Std::Mem.read_all(r: MemReader)`・`Std::Mem.close_quietly(c: MemWriter)` として `stdlib/memio.lm`(`require "std/memio"`)に置く。`Std::IO` ではなく `Std::Mem` にしたのは、`Std::IO` に具体型の関数を置くと、#36 の後に任意の `Writer` を受ける `Std::IO.write_all` へ置き換えるとき名前が衝突するため。`write_all` は `Result[Unit, IoError]`、`read_all` は `Result[Bytes, IoError]`(読み切りの途中の失敗は、それまでのバイトを捨てて `Err`)。
3. **メモリ上の具体型 `MemReader`・`MemWriter`(構造体、トップレベル)。** 契約の部分read・部分write・進捗0・保留の失敗を再現するための設定を持つ。
   - `Std::Mem.reader(data, chunk, fail_at)`: 1回の最大バイト数 `chunk`(部分read)。`fail_at >= 0` なら、その位置までのバイトを先に返し、その後の read は `Err(Other)`(保留の失敗。以後も同じ失敗を返す)。負なら失敗しない。
   - `Std::Mem.writer(room, fail_at)`: 1回に受け付ける最大バイト数 `room`(0 なら進捗0)。`fail_at >= 0` なら、総計がその数に達した後の write は `Err(Other)`。`Std::Mem.contents(w)`(書いた内容)と `Std::Mem.calls(w)`(write の呼出し回数)で観察する。
   - 可変な状態は `Array[Int]` に持つ(構造体のフィールドは再代入できず、配列は参照で共有されるため)。
   - `MemWriter` は `Writer` と `Closer` を実装する。`MemReader` は `Reader` だけ(`Closer` の表は `MemWriter` とテスト内の `TestHandle` に適用する)。
4. **`write_all` の長さ0の入力は、`write` を呼ばずに成功する。** 進捗0の規則は「長さが正の入力」だけが対象(ADR 0056 決定4)。進捗0以外の失敗(`write` の `Err`)は、そのまま返す(書いた分は残る)。負の戻り値は進捗0と同様に `WriteZero` にする(契約外の値で無限反復しないため)。
5. **閉じた後の `read`・`write` の動作は決めない。** ADR 0056 は `close` の2回目の `Err(Closed)` だけを決めている。`MemReader`・`MemWriter` は、閉じた後も `read`・`write` を受け付ける(`Closed` を返さない)。必要になったら別に決める。
6. **失敗の `kind` は `Other`**(`MemReader`・`MemWriter` の設定された失敗)。Hostの失敗コードからの対応は ADR 0056 の通り未決。
7. 言語の制約への対応: `!` が無いので `while done == false`、空の配列と `None` は型注釈つきの変数(`xs: Array[Int] = []`、`f: Option[IoError] = None`)で作る。`main` は Int/Unit/`Result[Unit, Error]` だけなので、テストのプログラムは `run: String` を `puts` して標準出力で比べる。

## 範囲外(ADR 0056 の通り)
`copy`・`BufReader[R]` など Reader/Writer を型パラメータとして受ける合成(#36 の後)、`File` 型と Host の fd 操作(Host ABI の決定後)、`Std::FS.read_text` の置換、MIR対応(`luma ir` は `Bytes` を使うため H001 のまま)。

## 影響
- `std/io` を読むプログラムでは、`Reader`・`Writer`・`Closer` がインターフェース名として予約される(同名の利用者の宣言は `LUMA-T005`)。`std/memio` を読むと、構造体名 `MemReader`・`MemWriter` も予約される。
- 新しい診断codeは無い。
