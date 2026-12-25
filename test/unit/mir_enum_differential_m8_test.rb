# frozen_string_literal: true

require "m8_helpers"
require "m8_enum_programs"

# Issue #34 受け入れ条件4(列挙型プログラムの差分テスト)。根拠: compiler_blueprint 7節・13節(参照評価器との比較)、CLAUDE.md 第7節、
# ADR 0018(case/inの評価順・束縛)、ADR 0019(Option/Result)、ADR 0039 第6節。参照評価器・AST経路VM・MIR VM・MIRインタプリタ・
# SSA・最適化で、値とtrap(code・メッセージ・Span)が一致する。ランダムは固定seed。ランダム比較は正しさの証明ではない。
class MIREnumDifferentialM8Test < Minitest::Test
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

  M8EnumPrograms::VALUES.each do |name, (text, expected)|
    define_method("test_enum_value_agrees_#{name.tr(' ', '_')}") do
      assert_equal expected, assert_all_agree(text, name).value
    end
  end

  M8EnumPrograms::TRAPS.each do |name, text|
    define_method("test_enum_trap_agrees_#{name.tr(' ', '_').delete("'")}") do
      assert assert_all_agree(text, name).trapped?, name
    end
  end

  # M6の列挙型プログラム(ADR 0018)も、MIR経路で同じ値・trapになる。
  EnumPrograms::PROGRAMS.each do |name, (text, expected)|
    define_method("test_m6_enum_program_agrees_#{name.tr(' ', '_')}") do
      assert_equal expected, assert_all_agree(text, name).value
    end
  end

  EnumPrograms::TRAPS.each do |name, text|
    define_method("test_m6_enum_trap_agrees_#{name.tr(' ', '_')}") do
      assert assert_all_agree(text, name).trapped?, name
    end
  end

  def test_division_by_zero_in_a_payload_is_r001_at_the_division
    text = M8EnumPrograms::TRAPS.fetch("division by zero in a payload")
    trap = assert_all_agree(text).trap
    assert_equal "LUMA-R001", trap.code
    assert_equal [text.index("1 / 0"), text.index("1 / 0") + 5], bytes_of(trap.primary_span)
  end

  def test_the_first_failing_payload_wins_over_a_later_one
    text = M8EnumPrograms::TRAPS.fetch("first failing payload wins")
    trap = assert_all_agree(text).trap
    assert_equal [text.index("1 % 0"), text.index("1 % 0") + 5], bytes_of(trap.primary_span)
  end

  def test_recursion_limit_traps_are_r002
    ["recursion limit with an option argument", "recursion limit building a list"].each do |name|
      assert_equal "LUMA-R002", assert_all_agree(M8EnumPrograms::TRAPS.fetch(name), name).trap.code
    end
  end

  def test_enum_value_reaches_the_result_as_an_enum_value
    result = assert_all_agree("case Some(3)\nin Some(x)\n  Some(x + 1)\nin None\n  Some(0)\nend\n")
    assert_equal Luma::EnumValue.new("Option", "Some", [4]), result.value
  end

  def test_random_enum_programs_fixed_seed
    rng = Random.new(20_261_234)
    trapped = Array.new(120) { assert_all_agree(M8EnumPrograms::Random.program(rng)) }.count(&:trapped?)
    assert_operator trapped, :>, 0, "trapする例も含まれる"
    assert_operator trapped, :<, 120, "trapしない例も含まれる"
  end
end
