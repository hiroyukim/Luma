# frozen_string_literal: true

require "m8_helpers"
require "m8_try_programs"

# Issue #38 受け入れ条件3(try(expr)の差分テスト)。根拠: ADR 0019(try: Okは中身・Errは早期return・評価順は左から右)、ADR 0041、
# compiler_blueprint 7節・13節。参照評価器・AST経路VM・MIR VM・MIRインタプリタ・SSA・最適化で、値とtrap(code・メッセージ・Span)が一致する。
# ランダムは固定seed。ランダム比較は正しさの証明ではない。
class MIRTryDifferentialM8Test < Minitest::Test
  include M8Helpers

  FUEL = 400_000

  def results(text)
    plain = mir(text)
    ssa_program = Luma::MIR::SSABuilder.new.build(plain)
    opt_program = Luma::MIR::Optimizer.new.optimize(ssa_program).program
    {
      "evaluator" => run_reference(text), "ast-vm" => run_ast_vm(text),
      "mir-vm" => run_vm_of(plain), "mir-interp" => run_interp_of(plain, fuel: FUEL),
      "ssa-vm" => run_vm_of(ssa_program), "ssa-interp" => run_interp_of(ssa_program, fuel: FUEL),
      "opt-vm" => run_vm_of(opt_program), "opt-interp" => run_interp_of(opt_program, fuel: FUEL)
    }
  end

  def assert_all_agree(text, label = text)
    all = results(text)
    reference = all.fetch("evaluator")
    all.each do |name, result|
      assert_equal reference.trapped?, result.trapped?, "#{label}: #{name}"
      assert_equal(reference.trapped? ? reference.trap : reference.value, result.trapped? ? result.trap : result.value,
                   "#{label}: #{name}")
    end
    reference
  end

  M8TryPrograms::VALUES.each do |name, (text, expected)|
    define_method("test_try_value_agrees_#{name.tr(' ', '_')}") do
      assert_equal expected, assert_all_agree(text, name).value
    end
  end

  M8TryPrograms::TRAPS.each do |name, text|
    define_method("test_try_trap_agrees_#{name.tr(' ', '_')}") do
      assert assert_all_agree(text, name).trapped?, name
    end
  end

  def test_division_by_zero_after_an_ok_try_is_r001_at_the_division
    text = M8TryPrograms::TRAPS.fetch("trap after an ok try")
    trap = assert_all_agree(text).trap
    assert_equal "LUMA-R001", trap.code
    assert_equal [text.index("try(half(n)) / 0"), text.index("try(half(n)) / 0") + 16], bytes_of(trap.primary_span)
  end

  def test_recursion_limit_through_try_is_r002
    assert_equal "LUMA-R002", assert_all_agree(M8TryPrograms::TRAPS.fetch("recursion limit through try")).trap.code
  end

  def test_random_try_programs_fixed_seed
    rng = Random.new(20_261_238)
    values = Array.new(80) { assert_all_agree(M8TryPrograms::Random.program(rng)).value }
    assert_operator values.count(&:negative?), :>, 0, "Errになる例も含まれる"
    assert_operator values.count { |v| !v.negative? }, :>, 0, "Okになる例も含まれる"
  end
end
