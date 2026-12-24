# frozen_string_literal: true

require "m8_helpers"
require "m8_struct_programs"

# Issue #33 受け入れ条件4(構造体プログラムの差分テスト)。根拠: compiler_blueprint 7節・13節(参照評価器との比較)、CLAUDE.md 第7節、
# ADR 0013(評価順・不変)、ADR 0035 第6節。参照評価器・AST経路VM・MIR VM・MIRインタプリタ・SSA・最適化で、値とtrap
# (code・メッセージ・Span)が一致する。ランダムは固定seed。ランダム比較は正しさの証明ではない。
class MIRStructDifferentialM8Test < Minitest::Test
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

  M8StructPrograms::VALUES.each do |name, (text, expected)|
    define_method("test_struct_value_agrees_#{name.tr(' ', '_')}") do
      assert_equal expected, assert_all_agree(text, name).value
    end
  end

  M8StructPrograms::TRAPS.each do |name, text|
    define_method("test_struct_trap_agrees_#{name.tr(' ', '_').delete("'")}") do
      assert assert_all_agree(text, name).trapped?, name
    end
  end

  def test_division_by_zero_in_a_field_initializer_is_r001_at_the_division
    text = M8StructPrograms::TRAPS.fetch("division by zero in a field initializer")
    trap = assert_all_agree(text).trap
    assert_equal "LUMA-R001", trap.code
    assert_equal [text.index("2 / z"), text.index("2 / z") + 5], bytes_of(trap.primary_span)
  end

  def test_the_first_failing_field_wins_over_a_later_one
    text = M8StructPrograms::TRAPS.fetch("trap in the second field after the first field's effect")
    assert_equal "LUMA-R003", assert_all_agree(text).trap.code
  end

  def test_recursion_limit_with_a_struct_argument_is_r002
    assert_equal "LUMA-R002",
                 assert_all_agree(M8StructPrograms::TRAPS.fetch("recursion limit with a struct argument")).trap.code
  end

  def test_struct_value_reaches_the_result_inside_an_array_expression
    text = "#{M8StructPrograms::POINT}def main: Int\n  [P.new(x: 1, y: 2)][0].y\nend\n"
    assert_equal 2, assert_all_agree(text).value
  end

  def test_random_struct_programs_fixed_seed
    rng = Random.new(20_261_233)
    trapped = Array.new(120) { assert_all_agree(M8StructPrograms::Random.program(rng)) }.count(&:trapped?)
    assert_operator trapped, :>, 0, "trapする例も含まれる"
    assert_operator trapped, :<, 120, "trapしない例も含まれる"
  end
end
