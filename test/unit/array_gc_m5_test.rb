# frozen_string_literal: true

require "minitest/autorun" unless defined?(Minitest::Test)
require "array_helpers"
require "heap_helpers"
require "array_programs"

# Issue #14(Array)+ Issue #15(GC)受け入れ条件: 配列が自作ヒープに載り、到達できる配列とその要素を保持し、
# 循環しない不要な配列を回収する。根拠: compiler_blueprint 7節(ルート)、3.4、ADR 0014・0017。
class ArrayGCM5Test < Minitest::Test
  include HeapHelpers
  include ArrayHelpers

  def test_array_is_a_heap_object_with_traced_elements
    string = @heap.allocate_string("x")
    array = @heap.allocate_array([string, 5])
    @roots.stack << array
    @heap.collect
    assert @heap.live?(array)
    assert @heap.live?(string)
    assert_equal [string, 5], @heap.fields(array)
  end

  def test_unreachable_array_and_its_elements_are_reclaimed
    string = @heap.allocate_string("x")
    array = @heap.allocate_array([string])
    @heap.collect
    refute @heap.live?(array)
    refute @heap.live?(string)
  end

  def test_push_and_set_mutate_in_place_and_are_traced
    array = @heap.allocate_array([])
    @roots.stack << array
    first = @heap.allocate_string("a")
    @heap.array_push(array, first)
    @heap.collect
    assert @heap.live?(first)
    replacement = @heap.allocate_string("b")
    @heap.array_set(array, 0, replacement)
    @heap.collect
    refute @heap.live?(first)
    assert @heap.live?(replacement)
    assert_equal ["b"], @heap.materialize(array)
  end

  def test_materialize_converts_nested_arrays
    inner = @heap.allocate_array([1, 2])
    outer = @heap.allocate_array([inner, @heap.allocate_string("s")])
    assert_equal [[1, 2], "s"], @heap.materialize(outer)
  end

  def test_logical_bytes_count_an_array_element_as_a_word
    @roots.stack << @heap.allocate_array([1, 2, 3])
    @heap.collect
    assert_equal 3 * Luma::Heap::WORD, @heap.stats.cycles.last.bytes_after
  end

  ArrayGCPrograms::GC_PROGRAMS.each do |name, text|
    define_method("test_gc_stress_agrees_#{name.tr(' ', '_')}") do
      ref, normal, stress = all_three(text)
      assert_equal [ref.value, ref.trap], [normal.value, normal.trap]
      assert_equal [ref.value, ref.trap], [stress.value, stress.trap]
    end
  end

  def test_stress_run_actually_collects_and_reclaims_garbage_arrays
    program = compile(ArrayGCPrograms::GC_PROGRAMS["garbage arrays in a loop"])
    vm = Luma::VM.new(heap: Luma::Heap.new(stress: true))
    result = vm.run(program)
    assert_equal 41, result.value
    assert_operator vm.heap.stats.collections, :>, 40
    assert_operator vm.heap.stats.reclaimed, :>, 30
  end
end
