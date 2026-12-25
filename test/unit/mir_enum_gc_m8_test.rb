# frozen_string_literal: true

require "m8_helpers"
require "m8_enum_programs"

# Issue #34 受け入れ条件5(gc-stress=毎割当てで回収)。根拠: compiler_blueprint 7節(ObjRef・ルート・gc-stress)、
# CLAUDE.md 第7節(GCのルート)、ADR 0014(列挙型のpayloadはfieldsで走査)、ADR 0039 第5節。MIR経路(MIRインタプリタ=値環境が
# ルート、バイトコード=隠しslotがフレームのルート)で、毎割当てで回収しても値とtrapが変わらず、ルート漏れがないことを確かめる。
class MIREnumGCM8Test < Minitest::Test
  include M8Helpers

  def same_outcome(expected, result, label)
    assert_equal expected.trapped?, result.trapped?, label
    outcome = ->(r) { r.trapped? ? r.trap : r.value }
    assert_equal outcome.call(expected), outcome.call(result), label
  end

  def test_gc_stress_keeps_value_and_trap_on_both_mir_paths
    texts = M8EnumPrograms::VALUES.values.map(&:first) + M8EnumPrograms::TRAPS.values
    texts.each do |text|
      expected = run_reference(text)
      same_outcome(expected, run_mir_interp_gc(text).first, "interp: #{text}")
      same_outcome(expected, run_mir_vm_gc(text).first, "vm: #{text}")
    end
  end

  def test_gc_stress_on_optimized_mir_keeps_values
    M8EnumPrograms::VALUES.each do |name, (text, expected)|
      program = optimized(text).program
      assert_equal expected, run_mir_interp_gc(nil, program: program).first.value, name
      assert_equal expected, run_mir_vm_gc(nil, program: program).first.value, name
    end
  end

  def test_gc_stress_random_programs_fixed_seed
    rng = Random.new(79)
    40.times do
      text = M8EnumPrograms::Random.program(rng)
      expected = run_reference(text)
      same_outcome(expected, run_mir_interp_gc(text).first, text)
      same_outcome(expected, run_mir_vm_gc(text).first, text)
    end
  end

  def test_stress_collects_on_every_allocation
    _result, heap = run_mir_interp_gc(M8EnumPrograms::VALUES.fetch("enum reassigned in a loop").first)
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

  # 割当ての順は 文字列"a" → Leaf("a") → 文字列"b" → Leaf("b") → Pair。回収の時点で、すでに作った一時値(まだ変数に入っていない
  # 文字列と内側の列挙値)が生きている(0 → 1 → 2 → 3 → 4)。ルートに登録していなければ、次の割当てで回収されて DanglingRef になる。
  NESTED = "enum T\n  Leaf(String)\n  Pair(T, T)\nend\ndef main: Int\n  " \
           "case Pair(Leaf(\"a\"), Leaf(\"b\"))\n  in Pair(l, r)\n    1\n  else\n    0\n  end\nend\n"

  def test_interpreter_keeps_unnamed_temporaries_alive_across_allocations
    heap = RecordingHeap.new(stress: true)
    result, = run_mir_interp_gc(NESTED, heap: heap)
    assert_equal 1, result.value
    assert_equal [0, 1, 2, 3, 4], heap.live_after_collect
  end

  def test_bytecode_path_keeps_the_same_temporaries_alive
    heap = RecordingHeap.new(stress: true)
    result, = run_mir_vm_gc(NESTED, heap: heap)
    assert_equal 1, result.value
    assert_equal [0, 1, 2, 3, 4], heap.live_after_collect
  end
end
