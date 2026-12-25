# frozen_string_literal: true

require "minitest/autorun" unless defined?(Minitest::Test)
require "map_helpers"
require "map_value_programs"
require "map_random_programs"

# Issue #52 受け入れ条件: 参照評価器・VM・--gc-stress のVMの値とtrapの一致(固定seedのランダム入力を含む)。
# 根拠: ADR 0058 決定2(挿入順、削除→再挿入は末尾、キーの等しさ)、ADR 0061。
class MapSemanticsTest < Minitest::Test
  include MapHelpers

  # --- 値の一致(参照評価器・VM・--gc-stress のVM。受け入れ条件「差分テスト」) ---
  MapValuePrograms::VALUES.each do |name, (body, expected)|
    define_method("test_value_agrees_#{slug(name)}") do
      all_three(MapPrograms.source(body)).each do |result|
        refute result.trapped?, name
        assert_equal expected, result.value, name
      end
    end
  end

  MapPrograms::TRAPS.each do |name, text|
    define_method("test_trap_agrees_#{slug(name)}") do
      ref, vm, stress = all_three(text)
      assert ref.trapped?, name
      assert_equal ref.trap, vm.trap
      assert_equal ref.trap, stress.trap
      assert_includes %w[LUMA-R001], ref.trap.code
    end
  end

  def test_trap_in_the_key_is_reported_at_the_key_division
    text = MapPrograms::TRAPS["trap in the key before the value"]
    trap = all_three(text).first.trap
    assert_equal "1 / 0", text_at(text, trap)
  end

  # 固定seedの乱数で set/remove/get/has/len の列を作り、Rubyの Hash の模型と、参照評価器・VM・--gc-stress が一致する。
  %i[int string].each do |key_type|
    [1, 2, 3, 7, 42, 2026].each do |seed|
      define_method("test_seeded_random_#{key_type}_keys_seed_#{seed}") do
        text, expected = MapRandomPrograms.build(seed, key_type: key_type)
        all_three(text).each_with_index do |result, i|
          refute result.trapped?, "seed #{seed} run #{i}"
          assert_equal expected, result.value, "seed #{seed} run #{i}"
        end
      end
    end
  end

  # --- 実行結果の値(materialize)。順序を保つ ---
  def test_empty_map_result_in_expression_mode
    all_three("Map[Int, String]()").each { |result| assert_equal({}, result.value) }
  end

  def test_heap_materializes_a_map_in_insertion_order
    heap = Luma::Heap.new
    map = heap.allocate_map
    heap.map_set(map, 2, heap.allocate_string("b"))
    heap.map_set(map, 1, heap.allocate_string("a"))
    heap.map_set(map, 2, heap.allocate_string("c"))
    heap.map_remove(map, 1)
    heap.map_set(map, 1, heap.allocate_string("z"))
    assert_equal [[2, "c"], [1, "z"]], heap.materialize(map).to_a
  end

  def test_materializing_a_map_that_contains_itself_does_not_loop
    heap = Luma::Heap.new
    map = heap.allocate_map
    heap.map_set(map, 1, map)
    assert_instance_of Luma::CycleValue, heap.materialize(map)[1]
  end
end
