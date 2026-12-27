# frozen_string_literal: true

require "m8_helpers"
require "m4_programs"

# Issue #26 受け入れ条件1・2: MIRは関数内CFGで、各ブロックは命令列と jump/branch/return/trap の終端を持つ。
# 根拠: compiler_blueprint 6節(MIR)・10節、ADR 0027 第3節。
class MIRLoweringM8Test < Minitest::Test
  include M8Helpers

  def test_straight_line_function_is_one_block_ending_in_return
    function = mir_function("def main: Int\n  1 + 2\nend\n")
    assert_equal 1, function.blocks.length
    assert_instance_of Luma::MIR::Return, function.blocks.first.terminator
    assert_equal function.blocks.first.id, function.entry
  end

  def test_if_becomes_branch_with_two_arms_and_a_join
    function = mir_function("def main: Int\n  if 1 < 2\n    10\n  else\n    20\n  end\nend\n")
    branch = function.blocks.first.terminator
    assert_instance_of Luma::MIR::Branch, branch
    assert_equal 4, function.blocks.length # 条件 / then / else / join
    joins = function.blocks.select { |b| b.terminator.is_a?(Luma::MIR::Return) }
    assert_equal 1, joins.length
  end

  def test_while_has_a_back_edge_to_the_loop_head
    function = mir_function("def main: Int\n  i = 0\n  while i < 3\n    i = i + 1\n  end\n  i\nend\n")
    back_edges = function.blocks.flat_map do |block|
      block.terminator.successors.select { |target| target.index <= block.id.index }
    end
    refute_empty back_edges
  end

  # 6節: 除算は結果が未使用でも消さない。0判定→branch→Trap終端 の形で、trapが辺として見える。
  def test_division_is_guarded_by_branch_to_a_trap_terminator
    function = mir_function("def main: Int\n  x = 0\n  10 / x\nend\n")
    trap = terminators(function).grep(Luma::MIR::Trap).first
    assert_equal :division_by_zero, trap.kind
    assert_equal "/", trap.operator
    guard = terminators(function).grep(Luma::MIR::Branch).first
    assert_includes function.blocks.find { |b| b.id == guard.then_target }.terminator.class.name, "Trap"
  end

  def test_trap_span_is_the_division_expression
    text = "def main: Int\n  x = 0\n  10 % x\nend\n"
    trap = terminators(mir_function(text)).grep(Luma::MIR::Trap).first
    assert_equal "%", trap.operator
    assert_equal [text.index("10 % x"), text.index("10 % x") + 6], bytes_of(trap.span)
  end

  # 3.1: 短絡。右辺は別ブロックにあり、左辺で決まる経路では実行されない。
  def test_short_circuit_rhs_lives_in_its_own_block
    function = mir_function("def main: Int\n  if false && (1 / 0 == 0)\n    1\n  else\n    2\n  end\nend\n")
    entry = function.blocks.first
    div = ->(block) { block.instructions.any? { |i| i.is_a?(Luma::MIR::Binary) && i.op == :div } }
    refute div.call(entry), "右辺の除算は入口のブロックで評価されない"
    assert function.blocks.any?(&div), "右辺の除算は別のブロックにある"
    assert_instance_of Luma::MIR::Branch, entry.terminator
  end

  def test_return_makes_following_code_disappear_without_unreachable_blocks
    function = mir_function("def f: Int\n  return 1\n  2\nend\ndef main: Int\n  f()\nend\n", "f")
    assert_equal 1, function.blocks.length
    assert_equal([0], function.blocks.map { |b| b.id.index })
  end

  # 5節: Procを命令の代わりに格納しない。命令・終端はデータ(Data)で、不変。
  def test_instructions_and_terminators_are_frozen_data_not_procs
    function = mir_function("def main: Int\n  i = 0\n  while i < 3\n    i = i + 10 / 2\n  end\n  i\nend\n")
    items = all_instructions(function) + terminators(function)
    items.each do |item|
      assert_kind_of Data, item
      assert item.frozen?
      item.to_h.each_value { |v| refute_kind_of Proc, v }
    end
  end

  def test_each_value_is_defined_once_and_ids_are_dense
    function = mir_function("def main: Int\n  a = 1\n  if a > 0 && a < 5\n    return 3\n  end\n  a / 1\nend\n")
    dests = all_instructions(function).filter_map(&:dest)
    assert_equal dests.uniq, dests
    assert_equal (0...dests.length).to_a, dests.map(&:index).sort
    assert_equal((0...function.blocks.length).to_a, function.blocks.map { |b| b.id.index })
  end

  def test_call_passes_arguments_left_to_right
    text = "def f(a: Int, b: Int): Int\n  a\nend\ndef main: Int\n  f(1, 2)\nend\n"
    call = all_instructions(mir_function(text)).grep(Luma::MIR::Call).first
    consts = all_instructions(mir_function(text)).grep(Luma::MIR::Const)
    assert_equal consts.map(&:dest), call.arguments
    assert_equal [1, 2], consts.map(&:value)
  end

  def test_lowered_program_passes_the_mir_verifier
    program = mir(M4Programs::VALUES.fetch("fib").first)
    assert_same program, Luma::MIR::Verifier.new.verify(program)
  end
end
