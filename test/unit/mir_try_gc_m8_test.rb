# frozen_string_literal: true

# rubocop:disable Lint/InterpolationCheck -- 単引用符の `#{}` はLumaのソース(補間)であり、Rubyの補間ではない

require "m8_helpers"
require "m8_try_programs"

# Issue #38 受け入れ条件4(gc-stressで結果が同じ。Err早期return時のルート漏れがない回帰)。
# 根拠: compiler_blueprint 7節、CLAUDE.md 第7節(待機中の値・戻り値をルートに含む)、ADR 0014・0039 第5節・ADR 0041。
class MIRTryGCM8Test < Minitest::Test
  include M8Helpers

  def assert_stress_agrees(text, expected = nil)
    reference = run_reference(text)
    expected ||= reference.value
    assert_equal expected, reference.value
    optimized = Luma::MIR::Optimizer.new.optimize(Luma::MIR::SSABuilder.new.build(mir(text))).program
    [nil, optimized].each do |program|
      assert_equal expected, run_mir_interp_gc(text, program: program).first.value
      assert_equal expected, run_mir_vm_gc(text, program: program).first.value
    end
  end

  M8TryPrograms::VALUES.each do |name, (text, expected)|
    define_method("test_gc_stress_keeps_the_value_#{name.tr(' ', '_')}") { assert_stress_agrees(text, expected) }
  end

  # 割当て済みの左オペランド(文字列)を待機させたまま、右の try がErrで早期returnする。Errのpayload(文字列)は返った後も生きている。
  PENDING = M8TryPrograms.src(
    M8TryPrograms::HALF.chomp, "def f(n: Int): Result[String, String]", '  s = "a#{n}"', '  t = "#{s}b"',
    "  u = try(half(n))", '  Ok("#{t}#{u}")', "end", "def main: Int", "  case f(3)", "  in Ok(s)", "    bytesize(s)",
    "  in Err(e)", '    x = "#{e}!!"', '    y = "#{x}#{e}"', "    bytesize(y) * 10 + bytesize(e)", "  end", "end"
  )

  def test_err_payload_survives_the_early_return_and_later_allocations
    assert_stress_agrees(PENDING, 104)
  end

  def test_ok_path_allocations_after_try_stay_rooted
    text = PENDING.sub("f(3)", "f(4)")
    assert_stress_agrees(text)
  end

  CHAIN = M8TryPrograms.src(
    "def mk(n: Int): Result[Array[String], String]", "  if n > 0", '    Ok(["a#{n}", "b"])', "  else",
    '    Err("no#{n}")', "  end", "end", "def f(n: Int): Result[Int, String]", "  xs = try(mk(n))",
    "  ys = try(mk(n - 1))", "  Ok(bytesize(xs[0]) + bytesize(ys[0]))", "end", M8TryPrograms::SHOW.chomp,
    "def main: Int", "  show(f(3)) * 100 + show(f(1)) + show(f(0))", "end"
  )

  def test_array_payloads_in_a_try_chain = assert_stress_agrees(CHAIN)

  def test_loop_with_early_err_leaves_no_temp_roots_and_garbage_is_reclaimed
    text = M8TryPrograms::VALUES.fetch("try inside a loop returns early").first
    _result, heap = run_mir_interp_gc(text)
    assert_equal 0, heap.temp_root_count
    _result, heap = run_mir_interp_gc(PENDING, stress: false)
    heap.collect
    assert_equal 0, heap.size
  end

  def test_gc_stress_with_an_early_err_in_a_deep_recursion
    text = M8TryPrograms::VALUES.fetch("recursive try").first
    assert_stress_agrees(text, -4)
  end
end
# rubocop:enable Lint/InterpolationCheck
