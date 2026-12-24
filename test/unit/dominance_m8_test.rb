# frozen_string_literal: true

require "m8_helpers"

# Issue #27 受け入れ条件1(支配関係・支配辺境)。根拠: compiler_blueprint 6節(支配関係・支配辺境)、ADR 0028 第2節。
# 手で組んだCFG(ひし形・ループ・入れ子)で、直近支配ノード(idom)・支配木・支配辺境を確かめる。
class DominanceM8Test < Minitest::Test
  include M8Helpers

  M = Luma::MIR

  def setup
    @types = Luma::HIR::TypeTable.new
    @span = Luma::Span.new(source_id: 0, start_byte: 0, end_byte: 1)
  end

  def id(index) = Luma::BlockId.new(index)

  def jump(target) = M::Jump.new(target: id(target), span: @span)

  def branch(then_id, else_id)
    M::Branch.new(condition: Luma::ValueId.new(0), then_target: id(then_id), else_target: id(else_id), span: @span)
  end

  def ret = M::Return.new(value: Luma::ValueId.new(0), span: @span)

  # edges: { 0 => [1, 2], 1 => [3], ... }。後続が2つならbranch、1つならjump、無ければreturn。
  def graph(edges)
    blocks = edges.map do |index, targets|
      terminator = case targets.length
                   when 0 then ret
                   when 1 then jump(targets.first)
                   else branch(*targets)
                   end
      M::Block.new(id: id(index), instructions: [], terminator: terminator)
    end
    M::Function.new(symbol: Luma::SymbolId.new(0), name: "f", params: [], locals: [], return_type: @types.id_of(:Int),
                    blocks: blocks, entry: id(0), span: @span)
  end

  def indexes(set) = set.map(&:index).sort

  DIAMOND = { 0 => [1, 2], 1 => [3], 2 => [3], 3 => [] }.freeze
  LOOP = { 0 => [1], 1 => [2, 3], 2 => [1], 3 => [] }.freeze

  def test_diamond_idom_and_tree
    dom = M::Dominance.new(graph(DIAMOND))
    assert_nil dom.idom(id(0))
    assert_equal([0, 0, 0], [1, 2, 3].map { |i| dom.idom(id(i)).index })
    assert_equal [1, 2, 3], indexes(dom.children(id(0)))
  end

  def test_diamond_dominates_is_reflexive_and_transitive
    dom = M::Dominance.new(graph(DIAMOND))
    assert dom.dominates?(id(0), id(3))
    assert dom.dominates?(id(1), id(1))
    refute dom.dominates?(id(1), id(3))
    refute dom.dominates?(id(3), id(0))
  end

  def test_diamond_dominance_frontier
    dom = M::Dominance.new(graph(DIAMOND))
    assert_equal [3], indexes(dom.frontier(id(1)))
    assert_equal [3], indexes(dom.frontier(id(2)))
    assert_empty dom.frontier(id(0))
    assert_empty dom.frontier(id(3))
  end

  def test_loop_idom_and_frontier
    dom = M::Dominance.new(graph(LOOP))
    assert_equal([0, 1, 1], [1, 2, 3].map { |i| dom.idom(id(i)).index })
    assert_equal [1], indexes(dom.frontier(id(2)))
    assert_equal [1], indexes(dom.frontier(id(1))), "ループヘッダは自分自身の辺境に入る"
    assert dom.dominates?(id(1), id(2))
  end

  def test_nested_diamonds
    edges = { 0 => [1, 5], 1 => [2, 3], 2 => [4], 3 => [4], 4 => [6], 5 => [6], 6 => [] }
    dom = M::Dominance.new(graph(edges))
    assert_equal 1, dom.idom(id(4)).index
    assert_equal 0, dom.idom(id(6)).index
    assert_equal [4], indexes(dom.frontier(id(2)))
    assert_equal [6], indexes(dom.frontier(id(4)))
    assert_equal [6], indexes(dom.frontier(id(5)))
  end

  def test_predecessors_and_reverse_postorder_start_at_entry
    dom = M::Dominance.new(graph(DIAMOND))
    assert_equal [1, 2], indexes(dom.predecessors(id(3)))
    order = dom.reverse_postorder.map(&:index)
    assert_equal 0, order.first
    assert_equal 3, order.last
    assert_equal [0, 1, 2, 3], order.sort
  end
end
