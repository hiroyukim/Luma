# frozen_string_literal: true

require "m8_helpers"
require "m4_programs"
require "ssa_programs"

# Issue #27 受け入れ条件6: 参照評価器・非最適化(AST経路のVM・MIR)・SSA・最適化(VMとMIRインタプリタ)で、値とtrapが一致する。
# 根拠: compiler_blueprint 13節、CLAUDE.md 第7節、ADR 0028 第8節。trapはcode・メッセージ・Span(バイト範囲)まで比べる。
# 固定seedのランダムプログラムを使う。MIRインタプリタには燃料(命令数の上限)を付け、無限ループを失敗にする。
# ランダム比較は正しさの証明ではない(設計書6節)。
class SSADifferentialM8Test < Minitest::Test
  include M8Helpers

  FUEL = 200_000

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

  M4Programs::VALUES.merge(M4ControlPrograms::VALUES).each do |name, (text, expected)|
    define_method("test_value_agrees_#{name.tr(' ', '_')}") do
      assert_equal expected, assert_all_agree(text, name).value
    end
  end

  M4TrapPrograms::TRAPS.each do |name, text|
    define_method("test_trap_agrees_#{name.tr(' ', '_')}") do
      assert assert_all_agree(text, name).trapped?, name
    end
  end

  SSAPrograms::VALUES.each do |name, (expected, text)|
    define_method("test_ssa_value_agrees_#{name.tr(' ()', '_')}") do
      result = assert_all_agree(text, name)
      assert_equal expected, result.value if expected
    end
  end

  SSAPrograms::TRAPS.each do |name, text|
    define_method("test_ssa_trap_agrees_#{name.tr(' ', '_')}") do
      assert assert_all_agree(text, name).trapped?
    end
  end

  def test_trap_inside_loop_keeps_message
    assert_equal "division by zero (/)", assert_all_agree(SSAPrograms::TRAPS.fetch("trap inside loop")).trap.message
  end

  def test_recursion_limit_trap_code
    assert_equal "LUMA-R002", assert_all_agree(SSAPrograms::TRAPS.fetch("recursion limit")).trap.code
  end

  def test_mir_interpreter_fuel_limit_stops_runaway_loops
    text = "def main: Int\n  i = 0\n  while true\n    i = i + 1\n  end\n  i\nend\n"
    assert_raises(Luma::MIR::Interpreter::OutOfFuel) { run_interp_of(ssa(text), fuel: 1000) }
    assert_raises(Luma::MIR::Interpreter::OutOfFuel) { run_interp_of(mir(text), fuel: 1000) }
  end

  def test_random_straight_line_programs_fixed_seed
    rng = Random.new(20_261_226)
    trapped = Array.new(150) { assert_all_agree(SSAPrograms::Random.straight_line(rng)) }.count(&:trapped?)
    assert_operator trapped, :>, 5, "生成器がtrapを含むこと"
    assert_operator trapped, :<, 145, "生成器が値を返す例を含むこと"
  end

  def test_random_loop_programs_fixed_seed
    rng = Random.new(77)
    trapped = Array.new(120) { assert_all_agree(SSAPrograms::Random.loop_program(rng)) }.count(&:trapped?)
    assert_operator trapped, :>, 3
    assert_operator trapped, :<, 115
  end
end
