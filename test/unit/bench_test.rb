# frozen_string_literal: true

require_relative "../test_helper"
require_relative "../../bench/luma_bench"

# 性能比較スクリプトの判定ロジック。実際の測定(別プロセス)は検査しない。
class BenchTest < Minitest::Test
  def result(tests, examples)
    { "tests" => { "seconds" => tests }, "examples" => { "seconds" => examples } }
  end

  def test_min_seconds_takes_the_smallest_sample
    assert_in_delta 1.0, LumaBench.min_seconds([1.4, 1.0, 2.2])
  end

  def test_min_seconds_rejects_empty_samples
    assert_raises(ArgumentError) { LumaBench.min_seconds([]) }
  end

  def test_ratio_at_threshold_is_not_a_regression
    rows = LumaBench.compare(result(10.0, 2.0), result(15.0, 3.0), threshold: 1.5)

    assert(rows.none? { |_, _, regressed| regressed })
  end

  def test_ratio_over_threshold_is_a_regression_for_that_item_only
    rows = LumaBench.compare(result(10.0, 2.0), result(15.1, 2.0), threshold: 1.5)

    assert_equal([["tests", true], ["examples", false]], rows.map { |key, _, regressed| [key, regressed] })
  end

  def test_items_missing_from_either_side_are_not_compared
    rows = LumaBench.compare({ "examples" => { "seconds" => 2.0 } }, result(10.0, 2.0))

    assert_equal ["examples"], rows.map(&:first)
  end

  def test_faster_current_is_not_a_regression
    rows = LumaBench.compare(result(10.0, 2.0), result(5.0, 1.0))

    assert(rows.none? { |_, _, regressed| regressed })
  end
end
