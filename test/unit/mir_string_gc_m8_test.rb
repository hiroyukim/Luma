# frozen_string_literal: true

require "m8_helpers"
require "m8_string_programs"

# Issue #31 受け入れ条件6(gc-stress=毎割当てで回収)。根拠: compiler_blueprint 7節(ObjRef・ルート・gc-stress)、
# CLAUDE.md 第7節(GCのルート)、ADR 0030 第5節。MIR経路(MIRインタプリタ=値環境がルート、バイトコード=隠しslotがフレームの
# ルート)で、毎割当てで回収しても値とtrapが変わらず、使う途中の一時値が回収されない(ルート漏れがない)ことを確かめる。
class MIRStringGCM8Test < Minitest::Test
  include M8Helpers

  def test_gc_stress_keeps_value_and_trap_on_both_mir_paths
    texts = M8StringPrograms::VALUES.values.map(&:first) + M8StringPrograms::TRAPS.values
    texts.each do |text|
      expected = run_reference(text)
      [run_mir_interp_gc(text).first, run_mir_vm_gc(text).first].each do |result|
        assert_equal expected.trapped?, result.trapped?, text
        assert_equal(expected.trapped? ? expected.trap : expected.value, result.trapped? ? result.trap : result.value,
                     text)
      end
    end
  end

  def test_gc_stress_on_optimized_mir_keeps_values
    M8StringPrograms::VALUES.each_value do |text, expected|
      program = optimized(text).program
      assert_equal expected, run_mir_interp_gc(nil, program: program).first.value, text
      assert_equal expected, run_mir_vm_gc(nil, program: program).first.value, text
    end
  end

  def test_gc_stress_random_programs_fixed_seed
    rng = Random.new(99)
    40.times do
      text = M8StringPrograms::Random.program(rng)
      expected = run_reference(text)
      result = run_mir_interp_gc(text).first
      assert_equal expected.trapped?, result.trapped?, text
      assert_equal(expected.trapped? ? expected.trap : expected.value, result.trapped? ? result.trap : result.value,
                   text)
    end
  end

  def test_stress_collects_on_every_allocation
    _result, heap = run_mir_interp_gc(M8StringPrograms::VALUES.fetch("string accumulated in a loop").first)
    assert_equal heap.stats.allocations, heap.stats.cycles.length
    assert_operator heap.stats.allocations, :>, 10
  end

  # --- ルート漏れ(一時値の回収)の回帰: 割当てのたびに、まだ使う途中の値が生きていること ---
  class RecordingHeap < Luma::Heap
    attr_reader :live_after_collect

    def collect
      super
      (@live_after_collect ||= []) << size
    end
  end

  TEMPORARIES = "def main: Int\n  bytesize(\"\#{\"ab\"}\#{\"cd\"}\")\nend\n"

  # 割当ての順は NewString(ab) → NewString(cd) → Concat。回収の時点で、すでに作った一時値(まだ変数に入っていない)が
  # 生きている(0個 → 1個 → 2個)。ルートに登録していなければ、次の割当てで回収されて DanglingRef になる。
  def test_interpreter_keeps_unnamed_temporaries_alive_across_allocations
    heap = RecordingHeap.new(stress: true)
    result, = run_mir_interp_gc(TEMPORARIES, heap: heap)
    assert_equal 4, result.value
    assert_equal [0, 1, 2], heap.live_after_collect
  end

  def test_bytecode_path_keeps_the_same_temporaries_alive
    heap = RecordingHeap.new(stress: true)
    result, = run_mir_vm_gc(TEMPORARIES, heap: heap)
    assert_equal 4, result.value
    assert_equal [0, 1, 2], heap.live_after_collect
  end

  def test_call_arguments_and_results_stay_rooted_across_calls
    text = "def id(s: String): String\n  t = \"\#{s}\#{s}\"\n  \"\#{t}!\"\nend\n" \
           "def main: Int\n  a = \"é\"\n  bytesize(id(id(a)))\nend\n"
    expected = run_reference(text).value
    assert_equal expected, run_mir_interp_gc(text).first.value
    assert_equal expected, run_mir_vm_gc(text).first.value
  end

  # 実行が終わればフレームは無いので、ガベージは全て回収できる(ルートを抱え込み続けない)。
  def test_garbage_is_reclaimed_after_the_run
    _result, heap = run_mir_interp_gc(M8StringPrograms::VALUES.fetch("string accumulated in a loop").first,
                                      stress: false)
    heap.collect
    assert_equal 0, heap.size
  end

  def test_interpreter_registers_itself_as_the_only_root_source_without_leaking_temp_roots
    _result, heap = run_mir_interp_gc(TEMPORARIES)
    assert_equal 0, heap.temp_root_count
  end

  def test_result_of_a_string_returning_main_is_materialized_not_an_obj_ref
    result, = run_mir_interp_gc("\"a\#{1}\"")
    assert_instance_of String, result.value
    assert_equal "a1", result.value
  end
end
