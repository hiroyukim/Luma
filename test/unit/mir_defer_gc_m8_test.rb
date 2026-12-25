# frozen_string_literal: true

# rubocop:disable Lint/InterpolationCheck -- 単引用符の `#{}` はLumaのソース(補間)であり、Rubyの補間ではない

require "m8_defer_helpers"
require "m8_defer_programs"

# Issue #39 受け入れ条件5(gc-stress・差分テスト(固定seed))。CLAUDE.md 第7節: GCのルートに待機中のdefer(登録時の写しの値)を含む。
# 根拠: compiler_blueprint 7節、ADR 0014・0020・0048。登録時の写しだけが指す文字列は、本体の実行まで回収されない。
class MIRDeferGCM8Test < Minitest::Test
  include M8DeferHelpers

  def assert_stress_agrees(text, label = text) = assert_defer_agrees(text, label, stress: true)

  M8DeferPrograms::VALUES.each do |name, (text, expected)|
    define_method("test_gc_stress_keeps_the_value_#{name.tr(' ', '_')}") do
      assert_equal expected, assert_stress_agrees(text, name).result.value
    end
  end

  # 登録時の文字列は、登録の後で変数を別の値にすると、写しだけが指す。大量の割当てを挟んでも、本体の実行時に生きている。
  PUSH = M8DeferPrograms::PUSH
  SNAPSHOT_ONLY = M8DeferPrograms.src(
    "def work(acc: Array[Int], n: Int): Int", '  s = "kept#{n}"', "  defer do", "    #{PUSH['bytesize(s)']}", "  end",
    '  s = "x"', "  i = 0", "  while i < 20", '    t = "garbage#{i}#{s}"', "    i = i + 1", "  end", "  n", "end"
  ) + M8DeferPrograms.main("acc = [0]", "r = work(acc, 7)", "r * 100 + acc[0]")

  def test_snapshot_only_string_survives_allocation_until_the_defer_runs
    assert_equal 705, assert_stress_agrees(SNAPSHOT_ONLY).result.value
  end

  # 戻り値の文字列は、deferの本体が割り当てている間も生きている(戻り値は返る前のルート)。
  RETURNED = M8DeferPrograms.src(
    "def work(acc: Array[Int]): String", '  s = "result"', "  defer do", '    u = "aaaa#{acc[0]}"',
    '    v = "#{u}bbbb"', "    #{PUSH['bytesize(v)']}", "  end", "  s", "end"
  ) + M8DeferPrograms.main("acc = [0]", "r = work(acc)", "bytesize(r) * 100 + acc[0]")

  def test_returned_value_stays_rooted_while_the_defer_allocates
    assert_equal 609, assert_stress_agrees(RETURNED).result.value
  end

  def test_gc_stress_with_a_trapping_defer_keeps_the_trap
    work = M8DeferPrograms.src("def work(z: Int): Int", '  s = "a#{z}"', "  defer do", '    t = "#{s}b"',
                               "    ignored = bytesize(t) / z", "  end", "  10 / z", "end")
    result = assert_stress_agrees(defer_prog(work, "work(0)")).result
    assert_equal 1, result.trap.notes.length
  end

  def test_no_temporary_roots_remain_and_garbage_is_reclaimed
    heap = Luma::Heap.new(stress: true)
    result = Luma::MIR::Interpreter.new(heap: heap).run(mir(SNAPSHOT_ONLY))
    assert_equal 705, result.value
    assert_equal 0, heap.temp_root_count
    heap.collect
    assert_equal 0, heap.size
  end

  def test_random_programs_under_gc_stress_fixed_seed
    rng = Random.new(20_261_240)
    Array.new(30) { assert_stress_agrees(M8DeferPrograms::Random.program(rng)) }
  end
end
# rubocop:enable Lint/InterpolationCheck
