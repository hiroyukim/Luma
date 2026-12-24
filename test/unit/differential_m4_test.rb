# frozen_string_literal: true

require "m4_helpers"
require "m4_programs"

# Issue #13 受け入れ条件5: 参照評価器とVMで値・trap(ゼロ除算位置、R002)が一致する。
# 根拠: compiler_blueprint 13節(差分検証)、5節、ADR 0008-6。終了しない入力は含めない(再帰上限・有限ループのみ)。
class DifferentialM4Test < Minitest::Test
  include M4Helpers

  def both(text)
    ast = parse(text)
    typed = Luma::TypeChecker.new.check(ast)
    [Luma::Evaluator.new.evaluate(ast), Luma::VM.new.run(Luma::Compiler.new.compile(typed))]
  end

  def assert_agree(text, label = text)
    ref, vm = both(text)
    assert_equal ref.trapped?, vm.trapped?, label
    if ref.trapped?
      assert_equal ref.trap, vm.trap, label # code・message・Spanがすべて一致
    else
      assert_equal ref.value, vm.value, label
    end
    [ref, vm]
  end

  M4Programs::VALUES.merge(M4ControlPrograms::VALUES).each do |name, (text, expected)|
    define_method("test_value_agrees_#{name.tr(' ', '_')}") do
      ref, vm = assert_agree(text, name)
      assert_equal expected, ref.value
      assert_equal expected, vm.value
    end
  end

  M4TrapPrograms::TRAPS.each do |name, text|
    define_method("test_trap_agrees_#{name.tr(' ', '_')}") do
      ref, vm = assert_agree(text, name)
      assert ref.trapped?, name
      assert vm.trapped?, name
    end
  end

  def test_recursion_limit_boundary_agrees
    ref, vm = assert_agree(chain(998))
    assert_equal [0, 0], [ref.value, vm.value]
    ref, vm = assert_agree(chain(999))
    assert_equal %w[LUMA-R002 LUMA-R002], [ref.trap.code, vm.trap.code]
  end

  def test_r002_span_is_the_call_that_hit_the_limit
    text = chain(999)
    ref, vm = both(text)
    start = text.index("down(n - 1)")
    expected = [start, start + "down(n - 1)".length]
    assert_equal expected, [ref.trap.primary_span.start_byte, ref.trap.primary_span.end_byte]
    assert_equal ref.trap.primary_span, vm.trap.primary_span
  end
end
