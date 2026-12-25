# frozen_string_literal: true

require "m4_helpers"
require "heap_helpers"

# Issue #49: 可変Arrayで作れる循環を、materializeが無限再帰せず表示する。根拠: ADR 0014(更新)、ADR 0055。
class HeapCycleTest < Minitest::Test
  include M4Helpers

  CYCLE_SOURCE = <<~LUMA
    struct Node
      kids: Array[Node]
    end

    def main: Int
      xs: Array[Node] = []
      n = Node.new(kids: xs)
      xs.push(n)
      m = n
      1
    end
  LUMA

  # ADR 0055: Issueの再現コード。履歴なし(既定)でも履歴あり(opt-in)でも、VMは1を返す。
  def test_vm_returns_one_for_the_cyclic_program
    assert_equal 1, run_vm(CYCLE_SOURCE).value
    result = Luma::VM.new(record_history: true).run(compile(CYCLE_SOURCE))
    assert_equal 1, result.value
    assert_operator result.stack_history.length, :>, 0
  end

  # ADR 0055: --trace(値スタックの表示)でも落ちず、循環の箇所は <cycle> と出る。
  def test_trace_shows_cycle_marker
    out = StringIO.new
    assert_equal 1, run_vm(CYCLE_SOURCE, trace: out).value
    assert_includes out.string, "<cycle>"
  end

  # ADR 0055: 最終値が循環を含んでも取り出せる。循環の戻り箇所だけが CycleValue になる。
  def test_materialize_marks_back_edge_only
    heap = Luma::Heap.new
    xs = heap.allocate(:array)
    node = heap.allocate_struct("Node", [xs])
    heap.fields(xs) << node
    value = heap.materialize(node)
    assert_equal "Node", value.type_name
    assert_equal Luma::CycleValue.new, value.fields[0][0]
    assert_equal "<cycle>", value.fields[0][0].to_s
    assert_equal "Node([<cycle>])", value.to_s
  end

  # ADR 0055: 循環でない共有(同じ参照が2回現れる)は展開する。
  def test_shared_non_cyclic_reference_is_expanded
    heap = Luma::Heap.new
    leaf = heap.allocate_struct("Leaf", [1])
    pair = heap.allocate_struct("Pair", [leaf, leaf])
    value = heap.materialize(pair)
    assert_equal [Luma::StructValue.new("Leaf", [1])] * 2, value.fields
  end

  # ADR 0055: 自己参照する配列も落ちない。
  def test_self_containing_array
    heap = Luma::Heap.new
    xs = heap.allocate(:array)
    heap.fields(xs) << xs
    assert_equal [Luma::CycleValue.new], heap.materialize(xs)
  end

  # Issue #49: 言語から作った循環ゴミを、write_fieldなしでGCが回収する。
  def test_language_made_cycle_garbage_is_collected
    heap = Luma::Heap.new
    result = Luma::VM.new(heap: heap).run(compile(CYCLE_SOURCE))
    assert_equal 1, result.value
    assert_operator heap.size, :>, 0
    cycle = heap.collect
    assert_equal 0, heap.size
    assert_operator cycle.reclaimed, :>=, 2
  end

  def test_language_made_cycle_under_gc_stress
    heap = Luma::Heap.new(stress: true)
    assert_equal 1, Luma::VM.new(heap: heap).run(compile(CYCLE_SOURCE)).value
    heap.collect
    assert_equal 0, heap.size
  end
end
