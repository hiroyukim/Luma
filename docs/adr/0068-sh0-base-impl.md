# ADR 0068: SH0 の基盤: 決定的な .lbc 出力・exec のコンパイラ部品の非読込み・bootstrap/(Issue #60)

日付: 2026-12-25 / 状態: 承認済み(2026-12-25、luma-cycleが自動承認。ユーザー委任。テスト3037件・RuboCop指摘なし、性能: 固定ワークロード比1.02、examples比0.71。元の記述: 実装 Issue #60 の設計判断。後から覆せる)。根拠は `docs/spec/self_hosting.md`(v0.2)2節・3節・7節 SH0・8節と ADR 0065。10節の未決事項(構造体のフィールド書込み、型パラメータ制約、既定メソッド、閉じた後の `read`・`write`、保留中の値の共有)には触れていない。

## 決定(Issue #60 の受け入れ条件の通り)
- `.lbc` は同じ入力・同じCLI引数で、バイト一致する。時刻・PID・乱数を入れない。
- `luma exec` の実行時に、Ruby製のコンパイラ部品を読み込まない(別Rubyプロセスの `$LOADED_FEATURES` で検査)。
- `bootstrap/README.md`(C0→C3 の手順)、`compiler/`、`docs/selfhost/status.md` を作る。存在しない段階は「未実装」と明記する。

## 暫定判断(Issue 本文がADR記録を指示した点)
1. **埋め込みソースの識別は、入口ファイルの basename(プロジェクトroot相対)にする。** 従来は、CLIに渡したパスをそのまま `source.path` に埋めていたので、絶対パス・cwd・相対/絶対の指定で `.lbc` が変わった(決定性違反)。プロジェクトrootは Loader と同じく「入口のあるディレクトリ」なので、入口の相対パスは basename になる。複数ファイルのプログラムは従来どおりソースを埋め込まない(ADR 0024)。影響: `exec` のtrap診断の表示が、入口のパスの指定の仕方に依らず `p.lm:2:3` になる(以前は指定したパスのまま)。`Serializer.dump` 自体は渡された `SourceFile` をそのまま使い、変えない(正規化はCLIの `build` で行う)。
2. **コンパイラ部品の遅延読込みは `Module#autoload` で行う。** 対象: Lexer、AST、ASTPrinter、Parser、Interfaces、Resolver、Loader、TypeChecker、Entry、Evaluator、Compiler、HIR、MIR。`lib/luma.rb` が先に読むのは、Span・Source・Diagnostic・Token・Types・Host・Builtins・値の型・Heap・Verifier・Serializer・Disassembler・VM・CLI だけ。理由: 呼出し側の変更が要らず(`Luma::Parser` と書けば、最初の参照で読む)、`build`・`run`・`tokens` など従来のコマンドの動作は変えずに、`exec`・`disasm` だけが読まない。`autoload` はRuby本体の機能で、外部gemも `eval` も使わない。`exec` と `disasm` が必要とする VM・Verifier・.lbc(Serializer)・Host・ヒープは先読みのまま。
3. **決定性の検査の範囲**: 同じプロジェクトを異なる絶対パス・cwd・相対/絶対で `build` した出力、`TZ`・`LANG` を変えた出力、全 `examples/` の2回の出力、複数ファイルの関数表がLoaderの展開順であること、トップレベルのキー順、末尾がLF1つであること。ホストのRuby版・OSが変わった場合の一致(3節5)は、環境が1つしか無いので**未検査**(JSONの整数は文字列で書くので、Rubyの版による浮動小数の差は入らない設計)。
4. **固定点の検査はCIに入れない**(ADR 0065 のとおり)。`bootstrap/README.md` の C1〜C3 は「未実装」の手順書で、実行すると失敗する旨を明記した。
5. `docs/diagnostics.md` に新しい診断codeは追加しない。

## 影響
- 変更: `lib/luma.rb`(autoload)、`lib/luma/cli.rb`(`ast_printer` の先読みを削除)、`lib/luma/cli/lbc_commands.rb`(`project_relative`)。
- 追加: `bootstrap/README.md`、`compiler/README.md`、`docs/selfhost/status.md`、教材 `docs/lessons/sh0-bootstrap.md`、テスト `test/integration/sh0_base_cli_test.rb`・`sh0_base_docs_test.rb`、`test/unit/sh0_determinism_random_test.rb`。
