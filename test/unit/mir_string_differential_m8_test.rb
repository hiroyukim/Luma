# frozen_string_literal: true

require "m8_helpers"
require "m8_string_programs"

# Issue #31 受け入れ条件5・6(文字列プログラムの差分テストとgc-stress)。根拠: compiler_blueprint 7節(参照評価器との比較、
# gc-stress)・13節、CLAUDE.md 第7節、ADR 0030 第5・6節。参照評価器・AST経路VM・MIR VM・MIRインタプリタ・SSA・最適化で、
# 値とtrap(code・メッセージ・Span)が一致する。ランダムは固定seed。ランダム比較は正しさの証明ではない。
class MIRStringDifferentialM8Test < Minitest::Test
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

  M8StringPrograms::VALUES.each do |name, (text, expected)|
    define_method("test_string_value_agrees_#{name.tr(' ', '_')}") do
      assert_equal expected, assert_all_agree(text, name).value
    end
  end

  M8StringPrograms::TRAPS.each do |name, text|
    define_method("test_string_trap_agrees_#{name.tr(' ', '_')}") do
      assert assert_all_agree(text, name).trapped?, name
    end
  end

  def test_division_trap_inside_interpolation_has_code_and_division_span
    text = M8StringPrograms::TRAPS.fetch("division by zero inside interpolation")
    trap = run_mir_interp(text).trap
    assert_equal "LUMA-R001", trap.code
    assert_equal [text.index("1 / z"), text.index("1 / z") + 5], bytes_of(trap.primary_span)
    assert_equal trap, run_mir_vm(text).trap
  end

  def test_recursion_limit_with_string_argument_is_r002
    assert_equal "LUMA-R002",
                 assert_all_agree(M8StringPrograms::TRAPS.fetch("recursion limit with string argument")).trap.code
  end

  def test_string_value_is_the_returned_value_of_an_expression_program
    assert_equal "a3btruec()",
                 assert_all_agree(M8StringPrograms::VALUES.fetch("interpolation of immediates").first).value
  end

  def test_random_string_programs_fixed_seed
    rng = Random.new(20_261_231)
    trapped = Array.new(120) { assert_all_agree(M8StringPrograms::Random.program(rng)) }.count(&:trapped?)
    assert_operator trapped, :>, 0, "trapする例も含まれる"
    assert_operator trapped, :<, 120, "trapしない例も含まれる"
  end
end
