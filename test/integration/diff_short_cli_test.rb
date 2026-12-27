# frozen_string_literal: true

require "minitest/autorun" unless defined?(Minitest::Test)
require "test_helper"
require "diff_harness"
require "tmpdir"

# Issue #64(SH2): 実物のC0とC1(compiler/main.lm をビルドした .lbc)を、短縮コーパスで比べる。すべて別プロセス(--disable-gems)。
# 根拠: Issue #64 の受け入れ条件2〜5、docs/spec/self_hosting.md 7節(SH2)・8節。
# 短縮の理由: C1は Ruby製VM上で動くので、入力×4形態×2実装のプロセス起動が積み上がる。完全版は `rake diff:full`(別タスク)。
class DiffShortCLITest < Minitest::Test
  include LumaTestHelper

  H = DiffHarness
  COMPILER = File.join(ROOT, "compiler")

  parallelize_me! # 別プロセスの待ちが主なので、テスト同士も重ねる(子プロセスの同時数は DiffHarness::PROCESS_SLOTS が止める)

  def self.report
    H::Memo.fetch([:diff_short_report]) do
      lbc = H::C1Build.build(COMPILER, File.join(Dir.mktmpdir, "c1.lbc"))
      H.compare(H::Corpus.short(root: ROOT), c0: H::Runners.shared_c0, c1: H::Runners.c1(lbc))
    end
  end

  def report = self.class.report

  # 受け入れ条件2: 短縮コーパスの全入力・4形態が、判定できている(落ちた入力は入力名つきで出る)。
  def test_every_input_and_mode_is_classified
    corpus = H::Corpus.short(root: ROOT)
    assert_equal corpus.size * H::MODES.size, report.results.size
    assert_equal(report.results.size, H::Report::STATUSES.sum { |s| report.count(s) })
    assert_equal 0, report.count(:load_failure), report.to_s
  end

  # 受け入れ条件3: 合格(ok?)は、全件が「一致」か「範囲外(未対応と明示)」のときだけ。
  def test_report_is_ok_only_when_everything_matches_or_is_out_of_scope
    all_good = report.count(:match) + report.count(:out_of_scope) == report.results.size
    assert_equal report.results.size.positive? && report.count(:match).positive? && all_good, report.ok?
  end

  # 受け入れ条件3: C1は Lexer(Issue #65)と Parser(Issue #66 の前半・後半)を持つので、tokens 系も ast 系も全件「一致」
  # (enums・lines/main の struct/enum/case/require/:: も含む)。範囲外・未対応は0。短縮コーパスは合格する。
  def test_current_c1_lexer_parser_state_is_visible_in_counts
    assert_equal 0, report.count(:mismatch), report.to_s
    assert_equal 0, report.count(:unsupported), report.to_s
    assert_equal [:match], statuses_of("tokens")
    assert_equal [:match], statuses_of("ast")
    assert_equal 0, report.count(:out_of_scope), report.to_s
    assert_predicate report, :ok?, report.to_s
  end

  def statuses_of(command) = report.results.select { |r| r.mode.first == command }.map(&:status).uniq

  # 受け入れ条件4(手順の確認): C1のソースへ変異を入れて作り直したC1が、実際に別の挙動になる。
  # 変異を入れたコピーからビルドする経路(Mutation#apply + C1Build)の動作確認(構文エラーの入力の終了コード2が、変異で0になる)。
  # Lexer・Parser の実変異は test/integration/sh2_lexer_mutation_test.rb・sh2_parser_mutation_test.rb。
  def test_mutated_c1_build_pipeline_changes_behaviour
    Dir.mktmpdir do |dir|
      m = H::Mutation.new(name: "exit-code-to-0", file: "main.lm",
                          from: "    host_exit(code)\n  end", to: "    host_exit(0)\n  end")
      m.apply(COMPILER, dir)
      lbc = H::C1Build.build(dir, File.join(dir, "c1.lbc"))
      sample = File.join(dir, "bad.lm")
      File.write(sample, "1 2\n")
      _o, _e, base = H::Runners.c1(H::C1Build.build(COMPILER, File.join(dir, "base.lbc"))).call(["ast"], sample)
      _o, _e, mutated = H::Runners.c1(lbc).call(["ast"], sample)
      assert_equal 2, base
      assert_equal 0, mutated
    end
  end

  # 変異テストの登録簿が、実在するソース(compiler/)に対して古くなっていない。
  def test_registered_mutations_still_apply_to_compiler_sources
    H::Mutation::CATALOG.each do |m|
      Dir.mktmpdir { |dir| m.apply(COMPILER, dir) }
    end
  end
end
