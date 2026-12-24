# frozen_string_literal: true

require "m8_helpers"
require "m4_programs"

# Issue #27 受け入れ条件3(定数畳み込み→到達不能削除→コピー伝播→不要計算削除)。
# 根拠: compiler_blueprint 6節(最適化の順序)、ADR 0028 第6節。除算のtrap保存と最適化ログは optimizer_trap_log_m8_test.rb。
class OptimizerM8Test < Minitest::Test
  include M8Helpers

  M = Luma::MIR

  def ops(function) = all_instructions(function).map { |i| i.respond_to?(:op) ? i.op : i.class.name.split("::").last }

  # --- 定数畳み込み ---
  def test_constant_expression_is_folded_to_one_const
    function = opt_function("def main: Int\n  2 + 3 * 4\nend\n")
    assert_equal [14], all_instructions(function).grep(M::Const).map(&:value)
    assert_empty all_instructions(function).grep(M::Binary)
  end

  def test_folding_uses_truncating_division_and_remainder_identity
    assert_equal(-3, run_interp_of(optimized("def main: Int\n  (0 - 7) / 2\nend\n").program).value)
    assert_equal(-1, run_interp_of(optimized("def main: Int\n  (0 - 7) % 2\nend\n").program).value)
  end

  def test_comparison_folds_to_bool_const
    function = opt_function("1 < 2")
    assert_equal [true], all_instructions(function).grep(M::Const).map(&:value)
  end

  def test_unary_negation_is_folded
    assert_equal [-5], all_instructions(opt_function("def main: Int\n  -(2 + 3)\nend\n")).grep(M::Const).map(&:value)
  end

  def test_constants_propagate_through_ssa_variables
    function = opt_function("def main: Int\n  x = 4\n  y = x * 2\n  y + 1\nend\n")
    assert_equal [9], all_instructions(function).grep(M::Const).map(&:value)
  end

  def test_arbitrary_precision_folding
    function = opt_function("def main: Int\n  100000000000 * 100000000000 * 100000000000\nend\n")
    assert_equal [10**33], all_instructions(function).grep(M::Const).map(&:value)
  end

  # --- 分岐の畳み込みと到達不能ブロックの削除 ---
  def test_constant_branch_becomes_jump_and_dead_arm_is_removed
    text = "def main: Int\n  if 1 < 2\n    10\n  else\n    20\n  end\nend\n"
    unoptimized = ssa_function(text)
    function = opt_function(text)
    assert_equal 1, function.blocks.length, "全ブロックがつながって1つになる"
    assert_operator unoptimized.blocks.length, :>, 1
    assert_equal [10], all_instructions(function).grep(M::Const).map(&:value)
    assert_equal 10, run_interp_of(optimized(text).program).value
  end

  def test_unreachable_blocks_are_removed_and_logged
    text = "def main: Int\n  if true\n    1\n  else\n    2\n  end\nend\n"
    removed = optimized(text).log.select { |entry| entry.pass == "unreachable-blocks" }
    refute_empty removed
    assert_match(/unreachable/, removed.first.reason)
  end

  def test_while_false_body_is_removed
    function = opt_function("def main: Int\n  i = 0\n  while false\n    i = i + 1\n  end\n  i\nend\n")
    assert_equal 1, function.blocks.length
    assert_equal [0], all_instructions(function).grep(M::Const).map(&:value)
  end

  # --- コピー伝播 ---
  def test_phi_with_identical_sources_is_propagated_away
    text = "def f(x: Int): Int\n  if x > 0\n    x\n  else\n    x\n  end\nend\ndef main: Int\n  f(3)\nend\n"
    assert_equal 1, all_instructions(ssa_function(text, "f")).grep(M::Phi).length
    function = opt_function(text, "f")
    assert_empty all_instructions(function).grep(M::Phi)
    refute_empty(optimized(text).log.select { |entry| entry.pass == "copy-propagation" })
  end

  def test_loop_phis_that_are_not_copies_are_kept
    text = "def main: Int\n  i = 0\n  while i < 3\n    i = i + 1\n  end\n  i\nend\n"
    assert_equal 1, all_instructions(opt_function(text)).grep(M::Phi).length
  end

  # --- 不要計算削除 ---
  def test_unused_pure_computation_is_removed
    text = "def f(a: Int, b: Int): Int\n  unused = a * b + 1\n  a\nend\ndef main: Int\n  f(1, 2)\nend\n"
    function = opt_function(text, "f")
    assert_equal ["Param"], ops(function)
    refute_empty(optimized(text).log.select { |entry| entry.pass == "dead-code" })
  end

  def test_dead_loop_carried_value_is_removed
    text = "def main: Int\n  i = 0\n  k = 0\n  while i < 3\n    k = k + 5\n    i = i + 1\n  end\n  i\nend\n"
    function = opt_function(text)
    assert_equal 1, all_instructions(function).grep(M::Phi).length, "kのphiは使われないので消える"
  end

  def test_calls_are_never_removed
    text = "def f(a: Int): Int\n  a\nend\ndef main: Int\n  unused = f(1)\n  2\nend\n"
    assert(all_instructions(opt_function(text)).any?(M::Call))
  end
end
