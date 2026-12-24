# frozen_string_literal: true

require "m8_helpers"
require "m4_programs"

# Issue #27 受け入れ条件1(phi挿入・名前変更)。根拠: compiler_blueprint 6節(SSA構築)、ADR 0028 第3節。
# 構築したSSAは: LoadLocal/StoreLocalが残らない、値は1回だけ定義、phiは前任ブロックと1対1、検証器を通る。
class SSABuilderM8Test < Minitest::Test
  include M8Helpers

  M = Luma::MIR

  def phis(function) = all_instructions(function).grep(M::Phi)

  def test_function_form_is_ssa_and_mutable_form_is_unchanged
    assert_equal :locals, mir_function("1").form
    assert_equal :ssa, ssa_function("1").form
  end

  def test_no_local_access_remains
    text = "def main: Int\n  x = 1\n  x = x + 2\n  x\nend\n"
    kinds = all_instructions(ssa_function(text)).map(&:class)
    refute_includes kinds, M::LoadLocal
    refute_includes kinds, M::StoreLocal
  end

  def test_straight_line_code_has_no_phi
    assert_empty phis(ssa_function("def main: Int\n  x = 1\n  x = x + 2\n  x\nend\n"))
  end

  def test_if_expression_join_gets_one_phi_with_both_arms
    function = ssa_function("def main: Int\n  c = 1 < 2\n  if c\n    10\n  else\n    20\n  end\nend\n")
    assert_equal 1, phis(function).length
    phi = phis(function).first
    assert_equal predecessors(function, phi), phi.sources.keys.sort_by(&:index)
    assert_equal [10, 20], phi.sources.values.map { |v| const_value(function, v) }.sort
  end

  def predecessors(function, phi)
    join = function.blocks.find { |block| block.instructions.include?(phi) }
    function.blocks.select { |block| block.terminator.successors.include?(join.id) }.map(&:id).sort_by(&:index)
  end

  def const_value(function, value)
    all_instructions(function).find { |i| i.dest == value }.value
  end

  def test_while_loop_header_gets_a_phi_per_loop_carried_variable
    text = "def main: Int\n  i = 0\n  s = 0\n  while i < 3\n    s = s + i\n    i = i + 1\n  end\n  s\nend\n"
    function = ssa_function(text)
    header = function.blocks.find { |block| block.instructions.first.is_a?(M::Phi) }
    assert_equal 2, header.instructions.take_while { |i| i.is_a?(M::Phi) }.length
    header.instructions.grep(M::Phi).each { |phi| assert_equal 2, phi.sources.length }
  end

  def test_loop_phi_back_edge_value_is_defined_later_in_the_function
    text = "def main: Int\n  i = 0\n  while i < 3\n    i = i + 1\n  end\n  i\nend\n"
    function = ssa_function(text)
    phi = phis(function).first
    back = phi.sources.values.max_by(&:index)
    defining = function.blocks.find { |block| block.instructions.any? { |i| i.dest == back } }
    refute_nil defining
    assert M::Verifier.new.verify(ssa(text))
  end

  def test_variable_not_live_after_the_branch_gets_no_phi
    text = "def main: Int\n  c = 1 < 2\n  if c\n    t = 5\n    t + 1\n  else\n    2\n  end\nend\n"
    assert_equal 1, phis(ssa_function(text)).length, "合流のphiは、if式の値の隠しローカル1つだけ(tは合流で生きていない)"
  end

  def test_params_are_read_by_param_instructions_in_the_entry_block
    function = ssa_function("def f(a: Int, b: Int): Int\n  a - b\nend\ndef main: Int\n  f(5, 2)\nend\n", "f")
    params = function.blocks.first.instructions.grep(M::Param)
    assert_equal function.params, params.map(&:local)
    assert_equal [function.params.length], [params.length]
    assert_equal function.params, function.locals.map(&:symbol), "SSAでは仮引数以外のローカルは残らない"
  end

  def test_reassigned_param_uses_new_value_after_assignment
    text = "def f(n: Int): Int\n  n = n + 1\n  n * 2\nend\ndef main: Int\n  f(4)\nend\n"
    assert_equal 10, run_interp_of(ssa(text)).value
  end

  def test_values_are_defined_once_and_numbered_densely
    function = ssa_function(M4ControlPrograms::VALUES.values.first.first)
    dests = all_instructions(function).filter_map(&:dest)
    assert_equal dests.uniq, dests
    assert_equal (0...dests.length).to_a, dests.map(&:index).sort
  end

  def test_result_verifies_for_all_sample_programs
    samples = M4Programs::VALUES.merge(M4ControlPrograms::VALUES).values.map(&:first) + M4TrapPrograms::TRAPS.values
    samples.each { |text| assert M::Verifier.new.verify(ssa(text)), text }
  end

  def test_input_must_be_a_valid_mutable_mir
    broken = mir("1")
    function = broken.functions.first.with(entry: Luma::BlockId.new(9))
    program = M::Program.new(types: broken.types, functions: [function], main: broken.main, span: broken.span)
    diagnostic = diagnostic_of { M::SSABuilder.new.build(program) }
    assert_equal "LUMA-M003", diagnostic.code
  end
end
