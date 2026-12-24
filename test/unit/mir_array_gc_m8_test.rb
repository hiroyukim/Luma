# frozen_string_literal: true

require "m8_helpers"
require "m8_array_programs"

# Issue #32 受け入れ条件5(gc-stress=毎割当てで回収)。根拠: compiler_blueprint 7節(ObjRef・ルート・gc-stress)、
# CLAUDE.md 第7節(GCのルート)、ADR 0014(配列の要素はfieldsで走査)、ADR 0033 第5節。MIR経路(MIRインタプリタ=値環境がルート、
# バイトコード=隠しslotがフレームのルート)で、毎割当てで回収しても値とtrapが変わらず、ルート漏れがないことを確かめる。
class MIRArrayGCM8Test < Minitest::Test
  include M8Helpers

  def same_outcome(expected, result, label)
    assert_equal expected.trapped?, result.trapped?, label
    outcome = ->(r) { r.trapped? ? r.trap : r.value }
    assert_equal outcome.call(expected), outcome.call(result), label
  end

  def test_gc_stress_keeps_value_and_trap_on_both_mir_paths
    texts = M8ArrayPrograms::VALUES.values.map(&:first) + M8ArrayPrograms::TRAPS.values
    texts.each do |text|
      expected = run_reference(text)
      same_outcome(expected, run_mir_interp_gc(text).first, "interp: #{text}")
      same_outcome(expected, run_mir_vm_gc(text).first, "vm: #{text}")
    end
  end

  def test_gc_stress_on_optimized_mir_keeps_values
    M8ArrayPrograms::VALUES.each do |name, (text, expected)|
      program = optimized(text).program
      assert_equal expected, run_mir_interp_gc(nil, program: program).first.value, name
      assert_equal expected, run_mir_vm_gc(nil, program: program).first.value, name
    end
  end

  def test_gc_stress_random_programs_fixed_seed
    rng = Random.new(77)
    40.times do
      text = M8ArrayPrograms::Random.program(rng)
      expected = run_reference(text)
      same_outcome(expected, run_mir_interp_gc(text).first, text)
      same_outcome(expected, run_mir_vm_gc(text).first, text)
    end
  end

  def test_stress_collects_on_every_allocation
    _result, heap = run_mir_interp_gc(M8ArrayPrograms::VALUES.fetch("array reassigned in a loop").first)
    assert_equal heap.stats.allocations, heap.stats.cycles.length
    assert_operator heap.stats.allocations, :>, 4
  end

  class RecordingHeap < Luma::Heap
    attr_reader :live_after_collect

    def collect
      super
      (@live_after_collect ||= []) << size
    end
  end

  NESTED = "def main: Int\n  g = [[1], [2]]\n  g[0][0]\nend\n"

  # 割当ての順は 内側[1] → 内側[2] → 外側。回収の時点で、すでに作った内側の配列(まだ変数に入っていない一時値)が
  # 生きている(0個 → 1個 → 2個)。ルートに登録していなければ、次の割当てで回収されて DanglingRef になる。
  def test_interpreter_keeps_unnamed_temporaries_alive_across_allocations
    heap = RecordingHeap.new(stress: true)
    result, = run_mir_interp_gc(NESTED, heap: heap)
    assert_equal 1, result.value
    assert_equal [0, 1, 2], heap.live_after_collect
  end

  def test_bytecode_path_keeps_the_same_temporaries_alive
    heap = RecordingHeap.new(stress: true)
    result, = run_mir_vm_gc(NESTED, heap: heap)
    assert_equal 1, result.value
    assert_equal [0, 1, 2], heap.live_after_collect
  end

  # 呼び先のフレームを捨てた後は、返された配列の参照だけが残る。要素の文字列は配列のfieldsからだけ辿れる(戻り値と、
  # 配列の要素の走査の両方が正しくないと、後続の割当てで回収されて壊れる)。
  RETURNED = "def make: Array[String]\n  [\"a\#{1}\", \"b\#{2}\"]\nend\n" \
             "def main: Int\n  xs = make()\n  t = \"\#{xs[0]}\#{xs[1]}\"\n  bytesize(t) * 10 + bytesize(xs[0])\nend\n"

  def test_returned_array_and_its_elements_stay_rooted_after_the_callee_frame_is_gone
    expected = run_reference(RETURNED).value
    assert_equal 42, expected
    assert_equal expected, run_mir_interp_gc(RETURNED).first.value
    assert_equal expected, run_mir_vm_gc(RETURNED).first.value
  end

  def test_array_argument_built_in_the_call_stays_rooted
    text = "def first(xs: Array[String]): Int\n  t = \"\#{xs[0]}!\"\n  bytesize(t) + bytesize(xs[1])\nend\n" \
           "def main: Int\n  first([\"ab\#{1}\", \"cd\"])\nend\n"
    expected = run_reference(text).value
    assert_equal expected, run_mir_interp_gc(text).first.value
    assert_equal expected, run_mir_vm_gc(text).first.value
  end

  # 配列に後から入れた(set/push)文字列と、置き換えられた古い要素。古い要素はガベージ、新しい要素は配列から生きている。
  def test_elements_stored_after_the_array_was_built_are_traced
    text = "def main: Int\n  xs = [\"o\"]\n  i = 0\n  while i < 4\n    xs.push(\"n\#{i}\")\n    " \
           "xs.set(0, \"s\#{i}\")\n    i = i + 1\n  end\n  " \
           "bytesize(xs[0]) * 100 + bytesize(xs[4]) * 10 + bytesize(xs[1])\nend\n"
    expected = run_reference(text).value
    assert_equal expected, run_mir_interp_gc(text).first.value
    assert_equal expected, run_mir_vm_gc(text).first.value
  end

  # 自己参照・共有: 同じ配列を2つの外側の配列に入れても、1回だけ生きていて壊れない。
  def test_shared_inner_array_is_reachable_through_both_outer_arrays
    text = "def main: Int\n  a = [1]\n  g = [a, a]\n  g[0].push(5)\n  h = [g[1]]\n  h[0][1] + g[1][1]\nend\n"
    expected = run_reference(text).value
    assert_equal 10, expected
    assert_equal expected, run_mir_interp_gc(text).first.value
    assert_equal expected, run_mir_vm_gc(text).first.value
  end

  def test_garbage_is_reclaimed_after_the_run
    _result, heap = run_mir_interp_gc(M8ArrayPrograms::VALUES.fetch("array reassigned in a loop").first,
                                      stress: false)
    heap.collect
    assert_equal 0, heap.size
  end

  def test_interpreter_leaves_no_temp_roots
    _result, heap = run_mir_interp_gc(NESTED)
    assert_equal 0, heap.temp_root_count
  end

  def test_result_array_is_materialized_not_obj_refs
    result, = run_mir_interp_gc("[[\"a\#{1}\"], [\"z\"]]")
    assert_equal [["a1"], ["z"]], result.value
  end
end
