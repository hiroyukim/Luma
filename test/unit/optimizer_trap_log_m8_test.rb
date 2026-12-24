# frozen_string_literal: true

require "m8_helpers"
require "m4_programs"

# Issue #27 受け入れ条件4・5・不変条件(除算はtrapを保存、最適化ログ、検証・冪等性)。
# 根拠: compiler_blueprint 6節(may_trap・最適化ログ)、CLAUDE.md 第7節、ADR 0028 第6〜7節。
class OptimizerTrapLogM8Test < Minitest::Test
  include M8Helpers

  M = Luma::MIR

  def log_of(text, pass) = optimized(text).log.select { |entry| entry.pass == pass }

  def ops(function) = all_instructions(function).map { |i| i.respond_to?(:op) ? i.op : i.class.name.split("::").last }

  # --- 除算はtrapを保存する ---
  def test_unused_division_by_unknown_divisor_is_not_removed
    text = "def f(a: Int, b: Int): Int\n  unused = a / b\n  7\nend\ndef main: Int\n  f(1, 0)\nend\n"
    function = opt_function(text, "f")
    assert_includes ops(function), :div
    assert(function.blocks.any? { |b| b.terminator.is_a?(M::Trap) }, "Trap終端への辺も残る")
    result = run_interp_of(optimized(text).program)
    assert_equal "LUMA-R001", result.trap.code
    assert_equal run_reference(text).trap, result.trap
  end

  def test_unused_remainder_is_not_removed
    text = "def f(a: Int, b: Int): Int\n  unused = a % b\n  7\nend\ndef main: Int\n  f(1, 2)\nend\n"
    assert_includes ops(opt_function(text, "f")), :rem
  end

  # 定数伝播で除数が0と分かると、ガードの分岐が畳まれてTrap終端が残る(trapも、Spanも保たれる)。
  def test_division_by_propagated_zero_still_traps_with_same_span
    text = "def main: Int\n  x = 0\n  10 / x\nend\n"
    result = run_interp_of(optimized(text).program)
    assert_equal run_reference(text).trap, result.trap
    assert_equal [text.index("10 / x"), text.index("10 / x") + 6], bytes_of(result.trap.primary_span)
    assert_equal result.trap, run_vm_of(optimized(text).program).trap
  end

  def test_unused_division_by_propagated_zero_still_traps
    text = "def main: Int\n  x = 0\n  unused = 10 / x\n  5\nend\n"
    assert_equal "LUMA-R001", run_interp_of(optimized(text).program).trap.code
  end

  def test_trap_ordering_is_preserved_when_folding_around_it
    text = "def main: Int\n  (1 / 0) + (2 % 0)\nend\n"
    assert_equal "division by zero (/)", run_interp_of(optimized(text).program).trap.message
  end

  def test_constant_division_is_not_folded_when_divisor_is_zero
    function = opt_function("def main: Int\n  1 / 0\nend\n")
    assert(function.blocks.any? { |b| b.terminator.is_a?(M::Trap) })
  end

  # --- ログ ---
  def test_log_entries_record_pass_rule_before_after_and_reason
    entry = log_of("def main: Int\n  2 + 3\nend\n", "const-fold").find { |e| e.rule == "fold-binary" }
    refute_nil entry
    assert_equal "main", entry.function
    assert_match(/add v\d+, v\d+/, entry.before)
    assert_match(/const 5/, entry.after)
    assert_match(/constant/, entry.reason)
  end

  def test_log_passes_appear_in_the_documented_order
    text = "def main: Int\n  a = 2 + 3\n  unused = a * 100\n  if a > 4\n    1\n  else\n    2\n  end\nend\n"
    passes = optimized(text).log.map(&:pass).uniq
    assert_equal %w[const-fold unreachable-blocks merge-blocks dead-code], passes
  end

  def test_removed_instruction_log_has_no_after
    entry = log_of("def main: Int\n  unused = 1 + 2\n  3\nend\n", "dead-code").first
    assert_nil entry.after
    assert_match(/const|add/, entry.before)
  end

  def test_log_text_is_printable
    text = Luma::MIR::Optimizer::LogPrinter.new.print(optimized("def main: Int\n  2 + 3\nend\n").log)
    assert_match(/^\[const-fold\] main fold-binary$/, text)
    assert_match(/^  before: v\d+ = add/, text)
    assert_match(/^  after: +v\d+ = const 5 : Int$/, text)
  end

  # --- 不変条件 ---
  def test_optimized_program_always_verifies_and_is_idempotent
    samples = M4Programs::VALUES.merge(M4ControlPrograms::VALUES).values.map(&:first) + M4TrapPrograms::TRAPS.values
    samples.each do |text|
      result = optimized(text)
      assert M::Verifier.new.verify(result.program), text
      assert_equal result.program, M::Optimizer.new.optimize(result.program).program, "idempotent: #{text}"
    end
  end

  def test_round_limit_stops_the_optimizer_and_logs_the_reason
    text = "def main: Int\n  a = 1 + 2\n  b = a + 3\n  c = b + 4\n  c\nend\n"
    result = M::Optimizer.new(max_rounds: 1).optimize(ssa(text))
    assert_equal "round-limit", result.log.last.rule
    assert_equal 10, run_interp_of(result.program).value
    assert M::Verifier.new.verify(result.program)
  end

  def test_nothing_to_optimize_logs_nothing
    program = ssa("def f(a: Int): Int\n  a\nend\ndef main: Int\n  f(1)\nend\n")
    assert_empty M::Optimizer.new.optimize(program).log
  end

  def test_optimizer_rejects_non_ssa_input
    assert_raises(ArgumentError) { M::Optimizer.new.optimize(mir("1")) }
  end

  def test_optimizer_does_not_touch_the_input_program
    program = ssa("def main: Int\n  2 + 3\nend\n")
    before = program.dup
    M::Optimizer.new.optimize(program)
    assert_equal before, program
  end
end
