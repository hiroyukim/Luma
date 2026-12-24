# frozen_string_literal: true

require "test_helper"
require "tmpdir"
require "luma/mir/egraph"
require_relative "egraph_helpers"
require_relative "../../bench/egraph_compare"

# Issue #30 受け入れ条件2・3(比較表と計測の記録)。根拠: compiler_blueprint 12節 M9(基準最適化と比較。規則・上限・
# 適用理由を表示)、13節(ベンチは環境・Ruby版・反復数・ウォームアップ・中央値とばらつきを記録)、14節(採用ゲート)、ADR 0037。
class EGraphCompareM9Test < Minitest::Test
  include LumaTestHelper

  EG = Luma::MIR::EGraph

  def example(name) = File.read(File.join(ROOT, "examples", name))

  def analyze(name, **) = EGraphCompare.analyze(example(name), **)

  def row(report, function) = report.rows.find { |r| r.function == function }

  # --- 比較表(受け入れ条件2): 前後の重み付きコスト ---
  # 設計書12節 M9, ADR 0031 第4節
  def test_smaller_example_scale_is_reduced_to_zero
    r = row(analyze("egraph.lm"), "scale")
    assert_equal [5, 5, 0], [r.before_cost, r.base_cost, r.egraph_cost]
    assert_equal :smaller, r.verdict
  end

  def test_smaller_example_shift_is_halved
    r = row(analyze("egraph.lm"), "shift")
    assert_equal [4, 2], [r.base_cost, r.egraph_cost]
    assert_equal :smaller, r.verdict
  end

  def test_smaller_example_in_the_compare_example
    r = row(analyze("egraph_compare.lm"), "folded_chain")
    assert_operator r.egraph_cost, :<, r.base_cost
    assert_equal :smaller, r.verdict
  end

  # 比較の「しなかった例」
  def test_not_smaller_examples_stay_the_same
    report = analyze("egraph_compare.lm")
    %w[plain known].each do |name|
      r = row(report, name)
      assert_equal r.base_cost, r.egraph_cost, name
      assert_equal :same, r.verdict, name
    end
  end

  # 採否ゲート(R002 6節)の観察。証明ではない
  def test_egraph_is_never_larger_than_the_baseline_on_the_examples
    %w[egraph.lm egraph_compare.lm opt.lm mir.lm].each do |name|
      analyze(name).rows.each do |r|
        assert_operator r.egraph_cost, :<=, r.base_cost, "#{name} #{r.function}"
        assert_operator r.egraph_count, :<=, r.base_count, "#{name} #{r.function}"
      end
    end
  end

  def test_instruction_count_is_reported_as_well_as_the_weighted_cost
    r = row(analyze("egraph.lm"), "scale")
    assert_operator r.before_count, :>, r.egraph_count
    assert_equal 1, r.egraph_count # param だけが残る(return は命令に数えない)
  end

  # --- e-graphのノード数・反復数・打切り理由 ---
  # ADR 0031 第9節: ログの「N rounds」と一致する
  def test_search_statistics_agree_with_the_optimization_log
    report = analyze("egraph.lm")
    search = report.searches.find { |s| s.function == "shift" }
    assert_equal :saturated, search.stop_reason
    assert_equal 4, search.rounds
    assert_equal 10, search.applications
    assert_operator search.nodes, :>, 0
    assert_match(/10 rule applications in 4 rounds/, report.log.map(&:reason).join("\n"))
  end

  def test_default_limits_do_not_cut_off_the_small_examples
    assert(analyze("egraph.lm").searches.all? { |s| s.stop_reason == :saturated })
  end

  # 意図的な打切り: ラウンド数を1にする
  def test_iteration_limit_cutoff_is_reported
    report = analyze("egraph.lm", limits: EG::Limits.new(max_iterations: 1))
    assert(report.searches.any? { |s| s.stop_reason == :iteration_limit })
    report.rows.each { |r| assert_operator r.egraph_cost, :<=, r.base_cost }
  end

  def test_node_limit_cutoff_is_reported_and_the_block_is_left_alone
    report = analyze("egraph.lm", limits: EG::Limits.new(max_nodes: 3))
    stopped = report.searches.select { |s| s.stop_reason == :node_limit }
    refute_empty stopped
    assert_operator stopped.first.nodes, :<=, 3
    r = row(report, "shift")
    assert_equal r.base_cost, r.egraph_cost, "探索できなかったブロックは書き換えない"
  end

  # 偽の時計(1回呼ぶごとに1秒進む)で、時間の上限を再現する
  def test_time_limit_cutoff_with_a_fake_clock
    clock = Struct.new(:now) { def monotonic_ns = (self.now += 1_000_000_000) }.new(0)
    report = analyze("egraph.lm", limits: EG::Limits.new(max_time_ns: 1), clock: clock)
    assert(report.searches.any? { |s| s.stop_reason == :time_limit })
  end

  # --- 表の書式 ---
  def test_table_lists_cost_before_and_after_and_the_search
    text = EGraphCompare.format_report(analyze("egraph.lm"))
    assert_match(/^function\s+before\s+base\s+egraph\s+verdict/, text)
    assert_match(%r{^scale\s+5\s+5\s+0\s+smaller\s+5/5/1$}, text)
    assert_match(/^guard\s+/, text)
    assert_match(/^function\s+block\s+nodes\s+rounds\s+applications\s+stop/, text)
    assert_match(/^shift\s+bb0\s+\d+\s+4\s+10\s+saturated$/, text)
    assert_includes text, "const 1, leaf 0, add 1, sub 1, mul 2"
  end

  def test_table_shows_the_stop_reason_when_cut_off
    text = EGraphCompare.format_report(analyze("egraph.lm", limits: EG::Limits.new(max_iterations: 1)))
    assert_match(/iteration_limit/, text)
  end
end

# 実行時間の計測とCLI(受け入れ条件3)。
class EGraphCompareTimingM9Test < Minitest::Test
  include LumaTestHelper

  def example(name) = File.read(File.join(ROOT, "examples", name))

  # --- 実行時間の計測(受け入れ条件3): 環境・反復数・ウォームアップ・中央値・ばらつき ---
  class StepClock
    def initialize(steps) = (@steps = steps.dup)

    def monotonic_ns = @steps.shift || raise("clock exhausted")
  end

  def measured
    # base と egraph を交互に測る: 1回ごとに開始・終了で2回読む。ウォームアップの2回分は捨てる。
    ticks = [0, 999, 0, 999, 100, 110, 200, 230, 300, 305, 400, 460, 500, 540, 600, 610]
    EGraphCompare::Timing.measure(example("egraph.lm"), runs: 3, warmup: 1, clock: StepClock.new(ticks))
  end

  def test_timing_excludes_the_warmup_and_records_the_environment
    timing = measured
    assert_equal [3, 1], [timing.runs, timing.warmup]
    assert_equal [10, 5, 40], timing.base_ns
    assert_equal [30, 60, 10], timing.egraph_ns
    assert_equal RUBY_VERSION, timing.ruby_version
  end

  def test_timing_reports_median_min_and_max
    summary = measured.base_summary
    assert_equal [10, 5, 40], [summary.median, summary.min, summary.max]
    assert_equal 30, measured.egraph_summary.median
  end

  def test_timing_summary_of_an_even_count_uses_the_mean_of_the_middle_two
    assert_equal 25.0, EGraphCompare::Summary.of([10, 20, 30, 40]).median
    assert_equal 0.0, EGraphCompare::Summary.of([7, 7]).stddev
  end

  def test_timing_rejects_zero_runs_and_negative_warmup
    assert_raises(ArgumentError) { EGraphCompare::Timing.measure("x", runs: 0, warmup: 0) }
    assert_raises(ArgumentError) { EGraphCompare::Timing.measure("x", runs: 1, warmup: -1) }
  end

  # --- CLI(別プロセス。開発道具なので --disable-gems は不要だが、gemを読ませない) ---
  def compare_cli(*args)
    cmd = [RbConfig.ruby, "--disable-gems", "-I#{File.join(ROOT, 'lib')}", File.join(ROOT, "bench/egraph_compare.rb"),
           *args]
    out, err, status = Open3.capture3(*cmd, chdir: ROOT)
    [out, err, status.exitstatus]
  end

  def test_cli_prints_the_comparison_table
    out, err, code = compare_cli("examples/egraph.lm")
    assert_equal 0, code, err
    assert_equal "", err
    assert_match(%r{^scale\s+5\s+5\s+0\s+smaller\s+5/5/1$}, out)
    assert_includes out, "未計測"
    refute_includes out.downcase, "faster"
  end

  def test_cli_limit_options_cause_a_cutoff
    out, = compare_cli("examples/egraph.lm", "--max-iterations", "1")
    assert_match(/iteration_limit/, out)
  end

  def test_cli_time_option_records_the_environment
    out, err, code = compare_cli("examples/egraph.lm", "--time", "--runs", "3", "--warmup", "1")
    assert_equal 0, code, err
    assert_includes out, "Ruby #{RUBY_VERSION}"
    assert_match(/runs: 3/, out)
    assert_match(/warmup: 1/, out)
    assert_match(/median/, out)
    assert_match(/stddev/, out)
    refute_includes out, "未計測"
  end

  def test_cli_rejects_a_missing_file_and_unknown_options
    _, err, code = compare_cli("examples/no_such_file.lm")
    assert_equal 1, code
    assert_match(/no_such_file/, err)
    _, err, code = compare_cli("examples/egraph.lm", "--bogus")
    assert_equal 1, code
    assert_match(/bogus/, err)
  end

  def test_cli_reports_a_compile_error_on_stderr
    Dir.mktmpdir do |dir|
      path = File.join(dir, "bad.lm")
      File.write(path, "def main: Int\n  undefined_name\nend\n")
      out, err, code = compare_cli(path)
      assert_equal 2, code
      assert_equal "", out
      assert_match(/LUMA-/, err)
    end
  end
end
