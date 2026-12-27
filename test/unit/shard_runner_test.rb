# frozen_string_literal: true

require "minitest/autorun" unless defined?(Minitest::Test)
require "test_helper"
require "shard_runner"
require "tmpdir"
require "rbconfig"

# Issue #84(開発基盤): test/run.rb がテストファイルを別Rubyプロセスへ分けて走らせる仕組み(ShardRunner)の検査。
# 分けても、実行するファイルの集合・出力の順序・集計・失敗の扱い(0件・読込失敗・非0・集計行なしは失敗)が変わらないこと。
# 根拠: Issue #84、ADR 0090、CLAUDE.md 4節(test/run.rb は0件・読込失敗・失敗・例外を非0終了にする)。
class ShardRunnerTest < Minitest::Test # rubocop:disable Metrics/ClassLength -- 仕組みごとに1テスト(対応表)
  include LumaTestHelper

  S = ShardRunner

  def files(count) = (1..count).map { |i| "/t/f#{format('%02d', i)}_test.rb" }

  # 分割: 全ファイルがちょうど1回ずつ入り、順序は決定的(同じ入力は同じ分割)。重いファイルは単独で、先頭に並ぶ。
  def test_chunks_cover_every_file_exactly_once_deterministically
    list = files(23) + ["/t/sh2_parser_corpus_test.rb", "/t/sh2_lexer_mutation_test.rb"]
    chunks = S.chunks(list.shuffle(random: Random.new(1)), 4)
    assert_equal list.sort, chunks.flatten.sort
    assert_equal chunks, S.chunks(list.shuffle(random: Random.new(2)), 4)
    assert_equal [["/t/sh2_lexer_mutation_test.rb"], ["/t/sh2_parser_corpus_test.rb"]], chunks.first(2).sort
    assert(chunks.none?(&:empty?))
  end

  # 別のテストファイルを require するファイルは、そのファイルと同じかたまりへ(別々の子だと、同じテストが2回走る)。
  def test_files_that_require_another_test_file_share_a_chunk # rubocop:disable Metrics/AbcSize
    Dir.mktmpdir do |dir|
      names = %w[a_test b_test c_test d_test e_test f_test g_test h_test]
      paths = names.to_h { |n| [n, File.join(dir, "#{n}.rb")] }
      names.each { |n| File.write(paths[n], "# x\n") }
      File.write(paths["b_test"], "require_relative \"g_test\"\n")
      File.write(paths["d_test"], "require \"a_test\"\n")
      [2, 4, 8].each do |jobs|
        chunks = S.chunks(paths.values, jobs)
        assert_equal paths.values.sort, chunks.flatten.sort
        assert_equal 1, chunks.count { |c| c.include?(paths["b_test"]) && c.include?(paths["g_test"]) }, jobs
        assert_equal 1, chunks.count { |c| c.include?(paths["d_test"]) && c.include?(paths["a_test"]) }, jobs
      end
    end
  end

  # 実際のテストの木で、require で結ばれたファイルが分かれていない(この木では、少なくとも2組)。
  def test_real_tree_keeps_required_test_files_together
    root = LumaTestHelper::ROOT
    chunks = S.chunks(S.test_files(root), 12)
    pairs = [%w[test/unit/mir_enum_gc_roots_m8_test.rb test/unit/mir_enum_gc_m8_test.rb],
             %w[test/integration/sh2_read_failure_cli_test.rb test/integration/sh2_main_cli_test.rb]]
    pairs.each do |a, b|
      assert_equal 1, chunks.count { |c| c.include?(File.join(root, a)) && c.include?(File.join(root, b)) }, a
    end
  end

  def test_chunks_of_nothing_is_nothing_and_one_job_is_one_chunk
    assert_empty S.chunks([], 4)
    chunks = S.chunks(files(5), 1)
    assert_equal [files(5)], chunks
  end

  # 集計行の読取り。形が違う出力は nil(成功にしない)。
  def test_parse_summary
    out = "Run options: --seed 42\n\n3 runs, 10 assertions, 1 failures, 2 errors, 4 skips\n"
    assert_equal({ runs: 3, assertions: 10, failures: 1, errors: 2, skips: 4 }, S.parse_summary(out))
    assert_nil S.parse_summary("no summary here\n")
    assert_nil S.parse_summary("")
  end

  def result(status: 0, output: "", summary: { runs: 1, assertions: 2, failures: 0, errors: 0, skips: 0 })
    S::Outcome.new(files: ["/t/a_test.rb"], status: status, output: output, summary: summary)
  end

  def test_aggregate_sums_counts_and_passes_only_when_all_pass
    a = result(summary: { runs: 3, assertions: 5, failures: 0, errors: 0, skips: 0 })
    b = result(summary: { runs: 2, assertions: 7, failures: 0, errors: 0, skips: 1 })
    total = S.aggregate([a, b])
    assert_equal({ runs: 5, assertions: 12, failures: 0, errors: 0, skips: 1 }, total.counts)
    assert total.passed
  end

  def test_aggregate_fails_on_nonzero_exit_missing_summary_failures_and_zero_runs
    zero = { runs: 0, assertions: 0, failures: 0, errors: 0, skips: 0 }
    refute S.aggregate([result(status: 1)]).passed, "子が非0で終わった"
    refute S.aggregate([result(summary: nil)]).passed, "集計行が無い"
    refute S.aggregate([result(summary: { runs: 1, assertions: 1, failures: 1, errors: 0, skips: 0 })]).passed
    refute S.aggregate([result(summary: { runs: 1, assertions: 1, failures: 0, errors: 1, skips: 0 })]).passed
    refute S.aggregate([result(summary: zero)]).passed, "0件を成功にしない"
    refute S.aggregate([]).passed, "ファイルが無い"
  end

  # 名前の絞り込み(-n)で該当が無い子は、Minitest が非0で終わるが、失敗ではない。実行数0・失敗0でこの表示があるときだけ。
  def test_child_with_nothing_matching_the_name_filter_is_not_a_failure
    zero = { runs: 0, assertions: 0, failures: 0, errors: 0, skips: 0 }
    idle = result(status: 1, output: "Nothing ran for filter: /x/\n", summary: zero)
    assert S.ok?(idle)
    refute S.ok?(result(status: 1, output: "boom\n", summary: zero)), "表示が無い非0は失敗"
    refute S.ok?(result(status: 1, output: "Nothing ran for filter\n", summary: { **zero, failures: 1 })), "失敗ありは失敗"
    refute S.aggregate([idle]).passed, "全体が0件なら失敗"
    assert S.aggregate([idle, result]).passed
  end

  # 実行: 偽の子コマンド(Rubyの小さなスクリプト)で、出力が入力の順序のまま・失敗が非0になることを確かめる。
  def fake_command(dir, behaviors)
    script = File.join(dir, "child.rb")
    File.write(script, <<~RUBY)
      files = ENV.fetch("LUMA_TEST_FILES").split("\\n")
      behaviors = #{behaviors.inspect}
      sleep(0.01 * (files.first.hash % 5))
      files.each { |f| puts "ran \#{File.basename(f)}" }
      b = files.map { |f| behaviors[File.basename(f)] }.compact.first
      puts "\#{files.size} runs, \#{files.size * 2} assertions, \#{b == :fail ? 1 : 0} failures, 0 errors, 0 skips" unless b == :nosummary
      exit(b == :crash ? 3 : (b == :fail ? 1 : 0))
    RUBY
    [RbConfig.ruby, script]
  end

  def run_fake(list, behaviors = {}, jobs: 3)
    Dir.mktmpdir do |dir|
      S.run(list, jobs: jobs, command: fake_command(dir, behaviors), env: {}, chdir: dir)
    end
  end

  def test_run_returns_outcomes_in_chunk_order_regardless_of_finish_order_and_jobs
    list = files(12)
    orders = [1, 2, 6].map { |jobs| run_fake(list, jobs: jobs).map(&:files).flatten }
    assert_equal list.sort, orders.first.sort
    chunked = [1, 2, 6].map { |jobs| S.chunks(list, jobs).flatten }
    assert_equal chunked, orders
  end

  def test_run_aggregates_a_passing_run
    outcomes = run_fake(files(7))
    total = S.aggregate(outcomes)
    assert total.passed
    assert_equal 7, total.counts[:runs]
    assert_equal 14, total.counts[:assertions]
  end

  def test_run_reports_failing_crashing_and_summaryless_children_as_failures
    { "f02_test.rb" => :fail, "f03_test.rb" => :crash, "f04_test.rb" => :nosummary }.each do |name, kind|
      outcomes = run_fake(files(5), { name => kind })
      refute S.aggregate(outcomes).passed, kind.to_s
    end
  end

  # 失敗した子の出力は、どのファイルかが分かる形でまとめて表示する。成功した子の出力は -v のときだけ。
  def test_report_names_failing_files_and_hides_passing_output_unless_verbose
    outcomes = run_fake(files(4), { "f02_test.rb" => :fail })
    quiet = S.report(outcomes, verbose: false)
    assert_includes quiet, "f02_test.rb"
    assert_includes quiet, "1 failures"
    refute_includes quiet, "ran f04_test.rb"
    loud = S.report(outcomes, verbose: true)
    assert_includes loud, "ran f04_test.rb"
    assert_includes loud, "ran f01_test.rb"
  end

  # 並列度の既定と上書き(環境変数 LUMA_TEST_JOBS。1なら分けない)。不正な値は拒否する。
  def test_jobs_default_and_override
    assert_equal [Etc.nprocessors, 1].max, S.jobs({})
    assert_equal 4, S.jobs({ "LUMA_TEST_JOBS" => "4" })
    assert_equal 1, S.jobs({ "LUMA_TEST_JOBS" => "1" })
    ["0", "x", "-1", ""].each { |bad| assert_raises(ArgumentError, bad) { S.jobs({ "LUMA_TEST_JOBS" => bad }) } }
  end

  # テストファイルの一覧は、名前順で決定的(test/**/*_test.rb)。
  def test_test_files_are_sorted_and_cover_the_tree
    list = S.test_files(LumaTestHelper::ROOT)
    assert_equal list.sort, list
    assert_includes list, File.join(LumaTestHelper::ROOT, "test/unit/shard_runner_test.rb")
    assert_operator list.size, :>, 200
  end
end
