# frozen_string_literal: true

require "minitest/autorun" unless defined?(Minitest::Test)
require "map_helpers"

# Issue #52 受け入れ条件: 自作ヒープの種別 :map(キーと値のObjRefのマーク、取り除いたキーの回収、上書きの位置)。
# 根拠: ADR 0058 決定2(ヒープとGC)、ADR 0014、ADR 0061。
class MapHeapTest < Minitest::Test
  include MapHelpers

  Fixture = Struct.new(:heap, :table, :kept, :gone, :kept_value, :gone_value)

  # ルートはmapだけ。キーと値の文字列は、mapの中からだけ参照される。
  def fixture
    heap = Luma::Heap.new
    pair = Fixture.new(heap, heap.allocate_map, heap.allocate_string("kept"), heap.allocate_string("gone"),
                       heap.allocate_string("v1"), heap.allocate_string("v2"))
    heap.map_set(pair.table, pair.kept, pair.kept_value)
    heap.map_set(pair.table, pair.gone, pair.gone_value)
    heap.add_root_source(Struct.new(:roots) { def each_gc_root(&) = roots.each(&) }.new([pair.table]))
    pair
  end

  def live_flags(pair, names) = names.map { |name| pair.heap.live?(pair.public_send(name)) }

  def test_removed_keys_and_values_are_collected_but_kept_ones_survive
    pair = fixture
    pair.heap.collect
    assert_equal [true] * 5, live_flags(pair, %i[table kept kept_value gone gone_value])
    refute_nil pair.heap.map_remove(pair.table, pair.gone)
    pair.heap.collect
    assert_equal [true, true, true, false, false], live_flags(pair, %i[table kept kept_value gone gone_value])
  end

  def test_unreachable_map_is_collected_with_its_contents
    heap = Luma::Heap.new
    map = heap.allocate_map
    key = heap.allocate_string("k")
    heap.map_set(map, key, 5)
    heap.collect
    refute heap.live?(map)
    refute heap.live?(key)
  end

  def test_map_overwrite_keeps_the_first_key_and_position
    heap = Luma::Heap.new
    map = heap.allocate_map
    heap.map_set(map, heap.allocate_string("a"), 1)
    heap.map_set(map, heap.allocate_string("b"), 2)
    heap.map_set(map, heap.allocate_string("a"), 3)
    keys = heap.map_keys(map).map { |ref| heap.string(ref) }
    assert_equal %w[a b], keys
    assert_equal 3, heap.map_get(map, heap.allocate_string("a")).last
    assert_equal 2, heap.map_length(map)
  end
end
