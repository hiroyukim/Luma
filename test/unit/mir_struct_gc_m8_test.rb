# frozen_string_literal: true

require "m8_helpers"
require "m8_struct_programs"

# Issue #33 受け入れ条件5(gc-stress=毎割当てで回収)。根拠: compiler_blueprint 7節(ObjRef・ルート・gc-stress)、
# CLAUDE.md 第7節(GCのルート)、ADR 0014(構造体のフィールドはfieldsで走査)、ADR 0035 第5節。MIR経路(MIRインタプリタ=値環境が
# ルート、バイトコード=隠しslotがフレームのルート)で、毎割当てで回収しても値とtrapが変わらず、ルート漏れがないことを確かめる。
class MIRStructGCM8Test < Minitest::Test
  include M8Helpers

  def same_outcome(expected, result, label)
    assert_equal expected.trapped?, result.trapped?, label
    outcome = ->(r) { r.trapped? ? r.trap : r.value }
    assert_equal outcome.call(expected), outcome.call(result), label
  end

  def test_gc_stress_keeps_value_and_trap_on_both_mir_paths
    texts = M8StructPrograms::VALUES.values.map(&:first) + M8StructPrograms::TRAPS.values
    texts.each do |text|
      expected = run_reference(text)
      same_outcome(expected, run_mir_interp_gc(text).first, "interp: #{text}")
      same_outcome(expected, run_mir_vm_gc(text).first, "vm: #{text}")
    end
  end

  def test_gc_stress_on_optimized_mir_keeps_values
    M8StructPrograms::VALUES.each do |name, (text, expected)|
      program = optimized(text).program
      assert_equal expected, run_mir_interp_gc(nil, program: program).first.value, name
      assert_equal expected, run_mir_vm_gc(nil, program: program).first.value, name
    end
  end

  def test_gc_stress_random_programs_fixed_seed
    rng = Random.new(78)
    40.times do
      text = M8StructPrograms::Random.program(rng)
      expected = run_reference(text)
      same_outcome(expected, run_mir_interp_gc(text).first, text)
      same_outcome(expected, run_mir_vm_gc(text).first, text)
    end
  end

  def test_stress_collects_on_every_allocation
    _result, heap = run_mir_interp_gc(M8StructPrograms::VALUES.fetch("struct reassigned in a loop").first)
    assert_equal heap.stats.allocations, heap.stats.cycles.length
    assert_operator heap.stats.allocations, :>, 5
  end

  class RecordingHeap < Luma::Heap
    attr_reader :live_after_collect

    def collect
      super
      (@live_after_collect ||= []) << size
    end
  end

  # 割当ての順は 文字列"a" → 内側User → 外側Team。回収の時点で、すでに作った一時値(まだ変数に入っていない文字列と内側の構造体)が
  # 生きている(0 → 1 → 2)。ルートに登録していなければ、次の割当てで回収されて DanglingRef になる。
  NESTED = "#{M8StructPrograms::USER}struct Team\n  lead: User\n  size: Int\nend\ndef main: Int\n  " \
           "t = Team.new(lead: User.new(name: \"a\", age: 3), size: 4)\n  t.lead.age\nend\n".freeze

  def test_interpreter_keeps_unnamed_temporaries_alive_across_allocations
    heap = RecordingHeap.new(stress: true)
    result, = run_mir_interp_gc(NESTED, heap: heap)
    assert_equal 3, result.value
    assert_equal [0, 1, 2], heap.live_after_collect
  end

  def test_bytecode_path_keeps_the_same_temporaries_alive
    heap = RecordingHeap.new(stress: true)
    result, = run_mir_vm_gc(NESTED, heap: heap)
    assert_equal 3, result.value
    assert_equal [0, 1, 2], heap.live_after_collect
  end

  # 呼び先のフレームを捨てた後は、返された構造体の参照だけが残る。フィールドの文字列・配列は構造体のfieldsからだけ辿れる
  # (戻り値と、フィールドの走査の両方が正しくないと、後続の割当てで回収されて壊れる)。
  RETURNED = "#{M8StructPrograms::BAG}def make: Bag\n  Bag.new(items: [1, 2], tag: \"a\#{1}\")\nend\n" \
             "def main: Int\n  b = make()\n  t = \"\#{b.tag}\#{b.tag}\"\n  " \
             "bytesize(t) * 10 + b.items[1] + bytesize(b.tag)\nend\n".freeze

  def test_returned_struct_and_its_fields_stay_rooted_after_the_callee_frame_is_gone
    expected = run_reference(RETURNED).value
    assert_equal 44, expected
    assert_equal expected, run_mir_interp_gc(RETURNED).first.value
    assert_equal expected, run_mir_vm_gc(RETURNED).first.value
  end

  def test_struct_argument_built_in_the_call_stays_rooted
    text = "#{M8StructPrograms::USER}def f(u: User): Int\n  t = \"\#{u.name}!\"\n  bytesize(t) + u.age\nend\n" \
           "def main: Int\n  f(User.new(name: \"ab\#{1}\", age: 5))\nend\n"
    expected = run_reference(text).value
    assert_equal expected, run_mir_interp_gc(text).first.value
    assert_equal expected, run_mir_vm_gc(text).first.value
  end

  # 構造体の中の配列に後から入れた文字列が、構造体を経由して生きている。
  def test_array_field_pushed_after_construction_is_traced_through_the_struct
    text = "struct S\n  xs: Array[String]\nend\ndef main: Int\n  s = S.new(xs: [\"o\"])\n  i = 0\n  while i < 4\n    " \
           "s.xs.push(\"n\#{i}\")\n    i = i + 1\n  end\n  bytesize(s.xs[0]) + bytesize(s.xs[4]) * 10\nend\n"
    expected = run_reference(text).value
    assert_equal 21, expected
    assert_equal expected, run_mir_interp_gc(text).first.value
    assert_equal expected, run_mir_vm_gc(text).first.value
  end

  # 同じ構造体を2つの外側が共有しても、1回だけ生きていて壊れない。
  def test_shared_inner_struct_is_reachable_through_both_outer_values
    text = "#{M8StructPrograms::POINT}struct W\n  a: P\n  b: P\nend\ndef main: Int\n  p = P.new(x: 4, y: 5)\n  " \
           "w = W.new(a: p, b: p)\n  v = [w.b]\n  v[0].y + w.a.x\nend\n"
    expected = run_reference(text).value
    assert_equal 9, expected
    assert_equal expected, run_mir_interp_gc(text).first.value
    assert_equal expected, run_mir_vm_gc(text).first.value
  end

  def test_garbage_is_reclaimed_after_the_run
    _result, heap = run_mir_interp_gc(M8StructPrograms::VALUES.fetch("struct reassigned in a loop").first,
                                      stress: false)
    heap.collect
    assert_equal 0, heap.size
  end

  def test_interpreter_leaves_no_temp_roots
    _result, heap = run_mir_interp_gc(NESTED)
    assert_equal 0, heap.temp_root_count
  end

  def test_struct_in_the_heap_materializes_to_a_struct_value
    heap = Luma::Heap.new
    inner = heap.allocate_struct("P", [1, heap.allocate_string("a")])
    value = heap.materialize(heap.allocate_struct("Q", [inner]))
    assert_equal Luma::StructValue.new("Q", [Luma::StructValue.new("P", [1, "a"])]), value
  end
end
