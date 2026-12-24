# frozen_string_literal: true

require "test_helper"
require "luma/mir/egraph"
require_relative "egraph_helpers"

# Issue #28(M9 e-graph基盤)。根拠: compiler_blueprint 6節、12節 M9、14節 R2、ADR 0029。
class EGraphLimitsM9Test < Minitest::Test
  include EGraphHelpers

  # --- 上限: ノード数・反復数・時間。打切りは「探索終了」として理由付きで返す ---
  def test_node_limit_stops_search_with_reason
    g = graph(EG::Limits.new(max_nodes: 3))
    g.add_const(1)
    g.add_const(2)
    g.add_const(3)
    assert_nil g.add_const(4)
    assert_equal :node_limit, g.stop_reason
    assert_equal 3, g.node_count
    assert_includes g.outcome.message, "ノード数"
    refute_predicate g.outcome, :saturated?
  end

  def test_node_limit_does_not_block_existing_nodes
    g = graph(EG::Limits.new(max_nodes: 1))
    c = g.add_const(1)
    assert_equal c, g.add_const(1)
    assert_nil g.stop_reason
  end

  def test_iteration_limit_stops_rebuild
    g = graph(EG::Limits.new(max_iterations: 2))
    a = g.add_leaf(:a)
    b = g.add_leaf(:b)
    (1..10).reduce(a) { |acc, i| g.add_op(:add, acc, g.add_const(i)) }
    (1..10).reduce(b) { |acc, i| g.add_op(:add, acc, g.add_const(i)) }
    g.union(a, b)
    outcome = g.rebuild
    assert_equal :iteration_limit, outcome.reason
    assert_predicate outcome, :stopped?
    assert_equal 2, outcome.iterations
    refute_predicate g, :congruent?
    assert_includes outcome.message, "反復数"
  end

  def test_iteration_limit_allows_exactly_enough_iterations
    g = graph(EG::Limits.new(max_iterations: 100))
    a = g.add_leaf(:a)
    b = g.add_leaf(:b)
    g.add_op(:add, a, a)
    g.add_op(:add, b, b)
    g.union(a, b)
    outcome = g.rebuild
    assert_predicate outcome, :saturated?
    assert_predicate g, :congruent?
  end

  def test_time_limit_in_add
    clock = FakeClock.new(10)
    g = graph(EG::Limits.new(max_time_ns: 35), clock)
    results = Array.new(6) { |i| g.add_const(i) }
    assert_equal :time_limit, g.stop_reason
    assert_includes results, nil
    assert_includes g.outcome.message, "時間"
  end

  def test_time_limit_in_rebuild
    clock = FakeClock.new(10)
    g = graph(EG::Limits.new(max_time_ns: 1_000), clock)
    a = g.add_leaf(:a)
    b = g.add_leaf(:b)
    g.add_op(:add, a, a)
    g.union(a, b)
    clock.step = 10_000
    outcome = g.rebuild
    assert_equal :time_limit, outcome.reason
  end

  def test_after_stop_no_new_nodes_are_added
    g = graph(EG::Limits.new(max_nodes: 1))
    g.add_const(1)
    assert_nil g.add_const(2)
    assert_nil g.add_leaf(:x)
    assert_equal 1, g.node_count
  end

  def test_limits_validate
    assert_raises(ArgumentError) { EG::Limits.new(max_nodes: 0) }
    assert_raises(ArgumentError) { EG::Limits.new(max_iterations: -1) }
    assert_raises(ArgumentError) { EG::Limits.new(max_time_ns: 0) }
  end

  def test_default_limits_are_finite
    limits = EG::Limits.new
    assert_kind_of Integer, limits.max_nodes
    assert_kind_of Integer, limits.max_iterations
    assert_kind_of Integer, limits.max_time_ns
  end

  # --- Rubyの再帰に依存しない: 深いチェーンでもSystemStackErrorにならない ---
  def test_deep_chain_without_recursion
    g = graph(EG::Limits.new(max_nodes: 200_000, max_iterations: 1_000_000))
    a = g.add_leaf(:a)
    b = g.add_leaf(:b)
    one = g.add_const(1)
    ca = a
    cb = b
    20_000.times do
      ca = g.add_op(:add, ca, one)
      cb = g.add_op(:add, cb, one)
    end
    g.union(a, b)
    assert_predicate g.rebuild, :saturated?
    assert g.equivalent?(ca, cb)
  end
end
