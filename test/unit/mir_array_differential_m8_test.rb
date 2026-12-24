# frozen_string_literal: true

require "m8_helpers"
require "m8_array_programs"

# Issue #32 受け入れ条件4(配列プログラムの差分テスト)。根拠: compiler_blueprint 7節・13節(参照評価器との比較)、CLAUDE.md 第7節、
# ADR 0017(R003・評価順)、ADR 0033 第6節。参照評価器・AST経路VM・MIR VM・MIRインタプリタ・SSA・最適化で、値とtrap
# (code・メッセージ・Span)が一致する。ランダムは固定seed。ランダム比較は正しさの証明ではない。
class MIRArrayDifferentialM8Test < Minitest::Test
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

  M8ArrayPrograms::VALUES.each do |name, (text, expected)|
    define_method("test_array_value_agrees_#{name.tr(' ', '_')}") do
      assert_equal expected, assert_all_agree(text, name).value
    end
  end

  M8ArrayPrograms::TRAPS.each do |name, text|
    define_method("test_array_trap_agrees_#{name.tr(' ', '_')}") do
      assert assert_all_agree(text, name).trapped?, name
    end
  end

  def test_out_of_range_trap_is_r003_at_the_index_expression
    text = M8ArrayPrograms::TRAPS.fetch("index equals length")
    [run_mir_interp(text), run_mir_vm(text)].each do |result|
      assert_equal "LUMA-R003", result.trap.code
      assert_equal "array index 1 is out of range (length 1)", result.trap.message
      assert_equal [text.index("a[1]"), text.index("a[1]") + 4], bytes_of(result.trap.primary_span)
    end
  end

  def test_set_out_of_range_span_is_the_whole_call
    text = M8ArrayPrograms::TRAPS.fetch("set out of range")
    trap = run_mir_interp(text).trap
    assert_equal "LUMA-R003", trap.code
    assert_equal [text.index("a.set(1, 2)"), text.index("a.set(1, 2)") + 11], bytes_of(trap.primary_span)
    assert_equal trap, run_mir_vm(text).trap
  end

  def test_division_by_zero_in_the_index_wins_over_the_range_check
    text = M8ArrayPrograms::TRAPS.fetch("division by zero before the range check")
    assert_equal "LUMA-R001", assert_all_agree(text).trap.code
  end

  def test_recursion_limit_with_array_argument_is_r002
    assert_equal "LUMA-R002",
                 assert_all_agree(M8ArrayPrograms::TRAPS.fetch("recursion limit with array argument")).trap.code
  end

  def test_array_value_is_the_returned_value_of_an_expression_program
    assert_equal [[1], [2, 3]], assert_all_agree("[[1], [2, 3]]\n").value
  end

  def test_random_array_programs_fixed_seed
    rng = Random.new(20_261_232)
    trapped = Array.new(120) { assert_all_agree(M8ArrayPrograms::Random.program(rng)) }.count(&:trapped?)
    assert_operator trapped, :>, 0, "trapする例も含まれる"
    assert_operator trapped, :<, 120, "trapしない例も含まれる"
  end
end
