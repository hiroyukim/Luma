# frozen_string_literal: true

require "test_helper"
require "luma/mir/egraph"
require_relative "egraph_helpers"

# Issue #28(M9 e-graph基盤)。根拠: compiler_blueprint 6節、12節 M9、14節 R2、ADR 0029。

# 固定seedのランダム比較: 素朴な合同閉包(不動点まで全ペアを比較)と一致する(仕様6節の合同閉包、R2)。
class EGraphRandomM9Test < Minitest::Test
  include EGraphHelpers

  def build_random(rng)
    g = graph
    ids = Array.new(4) { |i| g.add_leaf(:"v#{i}") }
    shapes = Array.new(4) { |i| [:leaf, i] }
    12.times do
      op = %i[add sub mul].sample(random: rng)
      l = rng.rand(ids.size)
      r = rng.rand(ids.size)
      ids << g.add_op(op, ids[l], ids[r])
      shapes << [op, l, r]
    end
    [g, ids, shapes]
  end

  def test_random_unions_match_naive_congruence_closure
    rng = Random.new(42)
    20.times do
      g, ids, shapes = build_random(rng)
      pairs = Array.new(3) { [rng.rand(4), rng.rand(4)] }
      pairs.each { |l, r| g.union(ids[l], ids[r]) }
      assert_predicate g.rebuild, :saturated?
      actual = ids.each_index.group_by { |i| g.find(ids[i]) }.values.sort
      assert_equal naive_partition(shapes, pairs), actual
    end
  end

  def test_rebuild_is_noop_without_unions
    g = graph
    g.add_op(:add, g.add_leaf(:a), g.add_const(1))
    outcome = g.rebuild
    assert_predicate outcome, :saturated?
    assert_equal 0, outcome.iterations
  end

  def root(parent, idx)
    idx = parent[idx] while parent[idx] != idx
    idx
  end

  def congruent_pair?(shapes, parent, first, second)
    a = shapes[first]
    b = shapes[second]
    return false unless a[0] == b[0] && a[0] != :leaf

    a[1..].zip(b[1..]).all? { |x, y| root(parent, x) == root(parent, y) }
  end

  def merge_congruent(shapes, parent)
    merged = false
    shapes.each_index.to_a.combination(2) do |first, second|
      next if root(parent, first) == root(parent, second) || !congruent_pair?(shapes, parent, first, second)

      parent[root(parent, first)] = root(parent, second)
      merged = true
    end
    merged
  end

  def naive_partition(shapes, pairs)
    parent = Array.new(shapes.size) { |i| i }
    pairs.each { |lhs, rhs| parent[root(parent, lhs)] = root(parent, rhs) }
    loop do
      merged = merge_congruent(shapes, parent)
      break unless merged
    end
    shapes.each_index.group_by { |i| root(parent, i) }.values.sort
  end
end
