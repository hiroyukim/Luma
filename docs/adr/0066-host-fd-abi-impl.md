# ADR 0066: Host の fd 操作・host_args・取り出し関数と偽I/O(Issue #58、SH0、ADR 0065 の実装)

日付: 2026-12-25 / 状態: 承認済み(2026-12-25、luma-cycleが自動承認。ユーザー委任。テスト3037件・RuboCop指摘なし、性能: 固定ワークロード比1.02、examples比0.71。元の記述: 実装 Issue #58 の設計判断。後から覆せる)。ADR 0065 の決定1・2をそのまま実装する。`docs/spec/self_hosting.md`(v0.2、承認済み)の未決事項(10節)は確定していない。

## 決定(ADR 0065 の通り。新しい意味は足さない)
組込み7つ: `host_open(String, Int): Int`、`host_read(Int, Int): Int`、`host_write(Int, Bytes): Int`、`host_close(Int): Int`、`host_args(): Array[String]`、`host_take_error_message(): String`、`host_take_bytes(): Bytes`。戻り値は 0以上が成功、負が失敗で `-r` が種別コード(1 NotFound、2 PermissionDenied、3 InvalidInput、7 Closed、8 Other。4・5・6 はLuma側)。失敗はtrapにしない。型の誤りは既存の診断(T001・T009)で拒否する。

## 暫定判断(この ADR で決めたこと)
1. **取り出す対象が無いとき(Issue #58 の指示)**: `host_take_error_message()` は空の `String`、`host_take_bytes()` は空の `Bytes` を返す。trap にしない。理由: 既存の札方式(`host_take_text`)が空を返すこと、失敗は値にする方針(CLAUDE.md第6節)、取り出し側が「無い」を空として扱えること。取り出すと保留は空に戻るので、2回目も空。
2. **保留中の値の寿命**: `host_open`・`host_read`・`host_write`・`host_close` の開始時に、取り出されなかった保留中のメッセージとバイト列を捨てる(ADR 0065 決定1)。`host_args` と取り出し関数は、保留中の値を捨てない。成功した操作の後に、古い失敗メッセージが残ることはない。`host_read` の成功(EOF の 0 を含む)で、バイト列が保留になる(EOF なら空)。
3. **開いていない fd は `Closed`(7)**: 閉じた fd と、一度も開いたことのない fd(負の値を含む)を区別しない。検査の順は、fd の状態 → 向き → `max` の範囲。つまり閉じた fd への `host_read(fd, 0)` は `Closed`。
4. **向きの違いは `InvalidInput`(3)**: 書き専用の fd への `host_read`、読み専用の fd への `host_write`。標準入力(0)への write、標準出力・標準エラー(1・2)への read も同じ。仕様に明記が無く、`Closed`・`Other` のどちらでもないため。
5. **標準入出力の close**: 0・1・2 も `host_close` で閉じられる(以後は `Closed`)。ただし注入されたIOの実体は閉じない(呼び出し側のもの)。0・1・2 は台帳(`Host::Resources`)の外に置くので、閉じ忘れとして数えない。ファイルの fd は 3 から振る(`Host::Resources.new(first: 3)`。既存の既定は 1 のまま)。
6. **種別コードの対応(OSのエラーから)**: `ENOENT`→NotFound、`EACCES`・`EPERM`・`EROFS`→PermissionDenied、`EISDIR`・`ENOTDIR`・`EINVAL`・`ENAMETOOLONG`・`ELOOP` と、パスにNULを含む場合と、不正な mode(0〜2以外)→InvalidInput、そのほか(`EIO`、読み書きの失敗)→Other。メッセージは `cannot open <path>: <OSのメッセージ>` の形(`host_read_text` の失敗と同じ流儀)。
7. **1回のreadの上限は 1 MiB**: `max` が巨大でもメモリを使い切らない。部分readは仕様で許されているので、呼出し側は0が来るまで反復する(誤りではない)。
8. **偽I/Oの形**: `Host::FileSystem#open(path, mode)`(mode は `:read`・`:write`・`:append`)が `readpartial(max)`・`write(bytes)`・`close` を持つIOを返す。標準入出力・引数は `Host::Fds.new(stdin:, stdout:, stderr:, file_system:, args:)` で注入する。書込みは、標準入出力ではフラッシュする。`readpartial` が EOFError を投げたら EOF(0)。CLI は標準入力を注入できる(`CLI.new(argv, stdin:)`)。`luma exec` の引数(`--`)は範囲外なので、CLI では `args` は空。
9. **新しい命令を7つ足す(ADR 0015 の互換追加)**: `FD_OPEN`・`FD_READ`・`FD_WRITE`・`FD_CLOSE`・`HOST_ARGS`・`HOST_TAKE_ERROR`・`HOST_TAKE_BYTES`。理由: 既存の1引数の組込み命令の枠(引数1個・結果1個、`HOST_*` の札方式)に収まらない(引数0〜2個)。オペランド(命令のオペランド)は無し。スタック(左が先に積む): `FD_OPEN`: String・Int → Int、`FD_READ`: Int・Int → Int、`FD_WRITE`: Int・Bytes → Int、`FD_CLOSE`: Int → Int、`HOST_ARGS`: → `Array[String]`、`HOST_TAKE_ERROR`: → String、`HOST_TAKE_BYTES`: → Bytes。名前は `[A-Z_]` だけ(ADR 0062 と同じ制約)。Verifier: 型違いは V012、スタック不足は V003、オペランドがあると V002。`.lbc` の `format_version` は 1 のまま。旧い `.lbc` は従来どおり読める。新しい命令を含む `.lbc` を旧い読込み側へ渡すと V001 で拒否される(前方互換なし。ADR 0015「将来のバージョン互換は未決」のまま)。
10. **GCのルート**: 取り出した `String`・`Bytes` は、結果をヒープへ割り当ててから(命令のオペランドは割当て中も値スタックに残す)、結果を積む。`host_args` の `Array[String]` は、各文字列を値スタックに積んでルートにしてから配列を割り当てる。保留中の値はHost(Ruby)側の値で、ヒープの値になるまでGCの対象外。`--gc-stress` で同じ結果になるテストあり。

## 範囲外・制約
- MIR化は範囲外。これらの組込みを使うプログラムは `luma ir` / `--via mir` で LUMA-H001 のまま。
- 札方式(`host_read_text`・`host_take_text`・`host_error_message`)、`host_write_line`、`Host::Console`、`Host::TextFiles` は変更しない(廃止は SH1)。
- `luma exec` の引数の受け渡し、`File` 型、`read_all`・`write_all`・`read_line`、`exit`・`env`・`stat`、時計・ネットワーク・ディレクトリ列挙は範囲外。
- 未決のまま(self_hosting.md 10節): 構造体のフィールド書込み、型パラメータ制約、既定メソッド、閉じた後の `read`・`write` の `File` 型での扱い、保留中の値のタスク間の共有(M10の前に再確認)。この ADR の判断3は、Host の fd 操作の層の話で、`File` 型の動作の確定ではない。
- 保留中の値はHostに1組だけで、協調的な実行では操作の直後に取り出す前提(ADR 0065)。

## 影響
- 追加: `lib/luma/host/fds.rb`・`fd_errors.rb`、`lib/luma/bytecode/verifier/fd_effects.rb`、`lib/luma/vm/arithmetic.rb`(VMのクラス長の上限のため、既存の `binary`・`divide` を移しただけ)。変更: `builtins.rb`、`host/file_system.rb`(`open`)、`host/resources.rb`(`first:`)、`evaluator.rb`・`evaluator/statements.rb`、`vm.rb`・`vm/host_ops.rb`・`vm/value_ops.rb`、`bytecode/verifier/{effects,structure}.rb`、`cli.rb`・`cli/execution.rb`。
- `docs/diagnostics.md`: 新しい診断codeは無い(既存の T001・T009・V001〜V003・V012・H001 を使う)。README の機能表、教材 `docs/lessons/sh0-host-fd.md`。
