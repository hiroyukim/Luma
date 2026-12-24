# frozen_string_literal: true

require_relative "../test_helper"
require_relative "../../bench/luma_bench"

# 性能比較スクリプトの判定ロジック。実際の測定(別プロセス)は検査しない。
class BenchTest < Minitest::Test
  def result(per_test:, files:)
    {
      "tests" => { "seconds" => per_test * 100, "seconds_per_test" => per_test },
      "examples" => { "seconds" => files.values.sum, "per_file" => files }
    }
  end

  def rows_by_key(baseline, current, **opts)
    LumaBench.compare(baseline, current, **opts).to_h { |r| [r.key, r] }
  end

  def test_min_seconds_takes_the_smallest_sample
    assert_in_delta 1.0, LumaBench.min_seconds([1.4, 1.0, 2.2])
  end

  def test_min_seconds_rejects_empty_samples
    assert_raises(ArgumentError) { LumaBench.min_seconds([]) }
  end

  def test_parse_test_count_reads_minitest_summary
    assert_equal 558, LumaBench.parse_test_count("Finished in 1s\n\n558 runs, 3275 assertions, 0 failures")
    assert_nil LumaBench.parse_test_count("no summary")
  end

  def test_ratio_at_threshold_is_not_a_regression
    rows = rows_by_key(result(per_test: 0.1, files: { "a.lm" => 1.0 }),
                       result(per_test: 0.15, files: { "a.lm" => 1.5 }), threshold: 1.5)

    assert rows.values.none?(&:regressed)
  end

  def test_ratio_over_threshold_is_a_regression_for_that_item_only
    rows = rows_by_key(result(per_test: 0.1, files: { "a.lm" => 1.0 }),
                       result(per_test: 0.151, files: { "a.lm" => 1.0 }), threshold: 1.5)

    assert rows["tests"].regressed
    refute rows["examples"].regressed
  end

  def test_more_tests_with_same_per_test_time_is_not_a_regression
    baseline = { "tests" => { "seconds" => 12.0, "seconds_per_test" => 0.025 } }
    current = { "tests" => { "seconds" => 24.0, "seconds_per_test" => 0.025 } } # 件数が2倍になっただけ

    refute LumaBench.compare(baseline, current).first.regressed
  end

  def test_examples_compare_only_files_present_in_both
    baseline = result(per_test: 0.1, files: { "a.lm" => 1.0 })
    current = result(per_test: 0.1, files: { "a.lm" => 1.0, "new.lm" => 50.0 }) # 新しいexampleは比較に入れない

    refute rows_by_key(baseline, current)["examples"].regressed
  end

  def test_falls_back_to_total_seconds_without_per_test_data
    baseline = { "tests" => { "seconds" => 10.0 } }
    current = { "tests" => { "seconds" => 16.0 } }

    assert LumaBench.compare(baseline, current).first.regressed
  end

  def test_items_missing_from_either_side_are_not_compared
    baseline = { "examples" => { "seconds" => 2.0, "per_file" => { "a.lm" => 2.0 } } }
    rows = LumaBench.compare(baseline, result(per_test: 0.1, files: { "a.lm" => 2.0 }))

    assert_equal ["examples"], rows.map(&:key)
  end

  def test_slower_tests_alone_do_not_gate_by_default
    baseline = { "tests" => { "seconds" => 10.0, "seconds_per_test" => 0.02 } }
    current = { "tests" => { "seconds" => 30.0, "seconds_per_test" => 0.06 } }
    row = LumaBench.compare(baseline, current).first

    assert row.regressed
    refute row.gate
    assert LumaBench.compare(baseline, current, gate_tests: true).first.gate
  end

  def test_workloads_gate_a_regression
    baseline = { "workloads" => { "seconds" => 1.0, "per_file" => { "fib.lm" => 1.0 } } }
    current = { "workloads" => { "seconds" => 2.0, "per_file" => { "fib.lm" => 2.0 } } }
    row = LumaBench.compare(baseline, current).first

    assert row.gate && row.regressed
  end

  def test_faster_current_is_not_a_regression
    rows = rows_by_key(result(per_test: 0.1, files: { "a.lm" => 1.0 }),
                       result(per_test: 0.05, files: { "a.lm" => 0.5 }))

    assert rows.values.none?(&:regressed)
  end
end
