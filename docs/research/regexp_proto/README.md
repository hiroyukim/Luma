# regexp_proto(研究用プロトタイプ。Issue #85 / R1)

- 目的: 方式比較の「命令数」の指標と、基準実装との差分テストの形を示す。Std::Regexp の実装ではない。
- 内容: パーサ、コンパイラ(Pike/Thompson 型の命令列)、基準の後戻り照合器、Pike VM、固定seedの生成器。
- 制約: Ruby の正規表現機能と外部gemを使わない。本体(lib/・compiler/・stdlib/)から参照しない。
- 検査: `bundle exec ruby -Ilib:test test/run.rb`(test/unit/research_regexp_proto_test.rb)。
- 結果の読み方: docs/research/regexp-experiment-plan.md。
