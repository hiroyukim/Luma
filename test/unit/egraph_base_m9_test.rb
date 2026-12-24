# frozen_string_literal: true

require "test_helper"
require "luma/mir/egraph"
require_relative "egraph_helpers"

# Issue #28(M9 e-graph基盤)。根拠: compiler_blueprint 6節、12節 M9、14節 R2、ADR 0029。
class EGraphBaseM9Test < Minitest::Test
  include EGraphHelpers

  # --- 6節: 対象はInt定数・SSA値(葉)・加減乗のみ ---
  def test_hashcons_shares_identical_nodes
    g = graph
    assert_equal g.add_const(1), g.add_const(1)
    assert_equal g.add_leaf(:v0), g.add_leaf(:v0)
    refute_equal g.add_leaf(:v0), g.add_leaf(:v1)
    a = g.add_op(:add, g.add_const(1), g.add_leaf(:v0))
    assert_equal a, g.add_op(:add, g.add_const(1), g.add_leaf(:v0))
    assert_equal 4, g.node_count
  end

  def test_operand_order_is_distinct_for_sub
    g = graph
    x = g.add_leaf(:x)
    y = g.add_leaf(:y)
    refute_equal g.add_op(:sub, x, y), g.add_op(:sub, y, x)
  end

  def test_unsupported_operators_are_rejected
    g = graph
    x = g.add_leaf(:x)
    %i[div rem lt eq phi call neg].each do |op|
      assert_raises(EG::UnsupportedNode, op.to_s) { g.add_op(op, x, x) }
    end
  end

  def test_only_integers_are_constants
    g = graph
    [true, nil, 1.5, "1"].each { |v| assert_raises(EG::UnsupportedNode) { g.add_const(v) } }
  end

  def test_arbitrary_precision_constants
    g = graph
    big = 2**100
    assert_equal g.add_const(big), g.add_const(2**100)
    refute_equal g.add_const(big), g.add_const(big + 1)
    assert_equal big, g.class_nodes(g.add_const(big)).first.payload
    refute_equal g.add_const(-big), g.add_const(big)
  end

  # --- 合同閉包とunion後の同値判定(R2 rebuilding) ---
  def test_union_makes_equivalent
    g = graph
    a = g.add_leaf(:a)
    b = g.add_leaf(:b)
    refute g.equivalent?(a, b)
    g.union(a, b)
    assert g.equivalent?(a, b)
    assert_equal g.find(a), g.find(b)
  end

  def test_congruence_closure_after_rebuild
    g = graph
    a = g.add_leaf(:a)
    b = g.add_leaf(:b)
    one = g.add_const(1)
    fa = g.add_op(:add, a, one)
    fb = g.add_op(:add, b, one)
    refute g.equivalent?(fa, fb)
    g.union(a, b)
    outcome = g.rebuild
    assert_predicate outcome, :saturated?
    assert g.equivalent?(fa, fb)
  end

  def test_congruence_propagates_through_depth
    g = graph
    a = g.add_leaf(:a)
    b = g.add_leaf(:b)
    top_a = (1..50).reduce(a) { |acc, i| g.add_op(:mul, acc, g.add_const(i)) }
    top_b = (1..50).reduce(b) { |acc, i| g.add_op(:mul, acc, g.add_const(i)) }
    g.union(a, b)
    assert_predicate g.rebuild, :saturated?
    assert g.equivalent?(top_a, top_b)
  end

  def test_congruence_after_chained_unions
    g = graph
    xs = %i[a b c].map { |n| g.add_leaf(n) }
    fs = xs.map { |x| g.add_op(:sub, x, x) }
    g.union(xs[0], xs[1])
    g.union(xs[1], xs[2])
    g.rebuild
    assert g.equivalent?(fs[0], fs[2])
    assert_equal 1, g.class_nodes(fs[0]).size
  end

  def test_add_after_union_finds_existing_class_once_clean
    g = graph
    a = g.add_leaf(:a)
    b = g.add_leaf(:b)
    fa = g.add_op(:add, a, a)
    g.union(a, b)
    g.rebuild
    assert_equal g.find(fa), g.find(g.add_op(:add, b, b))
  end

  def test_union_of_constants_keeps_both_nodes_in_class
    g = graph
    x = g.add_leaf(:x)
    k = g.add_const(5)
    g.union(x, k)
    g.rebuild
    assert_equal 2, g.class_nodes(x).size
  end
end
