# frozen_string_literal: true

require "test_helper"

class ExecutionTest < Minitest::Test
  include LumaTestHelper

  def parse(text)
    Luma::Parser.new(Luma::Lexer.new(source(text)).tokens).parse
  end

  def eval_ref(text) = Luma::Evaluator.new.evaluate(parse(text))

  def eval_vm(text) = Luma::VM.new.run(Luma::Compiler.new.compile(parse(text)))

  def test_spec_examples_on_both_engines
    { "1+2*3" => 7, "(1+2)*3" => 9, "10-3-2" => 5, "-7/3" => -2 }.each do |text, expected|
      assert_equal expected, eval_ref(text).value, "evaluator #{text}"
      assert_equal expected, eval_vm(text).value, "vm #{text}"
    end
  end

  def test_division_truncates_toward_zero_and_remainder_identity
    [[7, 3], [-7, 3], [7, -3], [-7, -3], [0, 5], [6, 3]].each do |a, b|
      q = Luma::IntMath.div(a, b)
      r = Luma::IntMath.rem(a, b)
      assert_equal a, (q * b) + r, "#{a} #{b}"
      assert_operator r.abs, :<, b.abs
    end
    assert_equal(-2, Luma::IntMath.div(-7, 3))
    assert_equal(-1, Luma::IntMath.rem(-7, 3))
    assert_equal(1, Luma::IntMath.rem(7, -3))
  end

  def test_arbitrary_precision
    text = "99999999999999999999 * 99999999999999999999"
    expected = 99_999_999_999_999_999_999**2
    assert_equal expected, eval_ref(text).value
    assert_equal expected, eval_vm(text).value
  end

  # Issue #48 / ADR 0053: 履歴は既定では保存しない。
  def test_stack_history_is_not_recorded_by_default
    result = eval_vm("1 + 2 * 3")
    assert_equal 7, result.value
    assert_empty result.stack_history
  end

  def test_stack_history_is_empty_for_a_trap_by_default
    result = eval_vm("1 / 0")
    assert_equal "LUMA-R001", result.trap.code
    assert_empty result.stack_history
  end

  def test_stack_transitions
    program = Luma::Compiler.new.compile(parse("1 + 2 * 3"))
    result = Luma::VM.new(record_history: true).run(program)
    assert_equal [[1], [1, 2], [1, 2, 3], [1, 6], [7]], result.stack_history
  end

  def test_spans_table_matches_instructions
    program = Luma::Compiler.new.compile(parse("1 + 2"))
    assert_equal program.instructions.length, program.spans.length
    assert_equal %i[CONST CONST ADD HALT], program.instructions.map(&:opcode)
  end

  def test_division_by_zero_trap_position_matches
    text = "1 + 10 / (5 - 5)"
    ref = eval_ref(text)
    vm = eval_vm(text)
    assert ref.trapped?
    assert vm.trapped?
    assert_equal "LUMA-R001", vm.trap.code
    assert_equal ref.trap.primary_span, vm.trap.primary_span
    assert_equal [4, 16], [vm.trap.primary_span.start_byte, vm.trap.primary_span.end_byte]
  end

  def test_remainder_by_zero_traps
    assert eval_vm("1 % 0").trapped?
    assert_equal eval_ref("1 % 0").trap, eval_vm("1 % 0").trap
  end

  def test_left_operand_trap_wins_over_right
    text = "(1/0) + (2%0)"
    assert_equal 0, eval_vm(text).trap.primary_span.start_byte # 括弧を含む範囲(ADR 0002)
    assert_equal eval_ref(text).trap, eval_vm(text).trap
  end

  def test_unary_plus_and_minus
    assert_equal(-3, eval_vm("-(+3)").value)
    assert_equal(-3, eval_ref("-(+3)").value)
  end

  def test_differential_random_expressions_fixed_seed
    rng = Random.new(20_260_101)
    300.times do
      text = random_expr(rng, 4)
      ref = eval_ref(text)
      vm = eval_vm(text)
      assert_equal ref.trapped?, vm.trapped?, text
      ref.trapped? ? assert_equal(ref.trap, vm.trap, text) : assert_equal(ref.value, vm.value, text)
    end
  end

  def test_vm_rejects_bytecode_without_halt_via_verifier
    program = Luma::Bytecode::Program.new(
      instructions: [Luma::Bytecode::Instruction.new(opcode: :CONST, operand: 0)], constants: [1], spans: [nil]
    )
    error = assert_raises(Luma::CompileError) { Luma::VM.new.run(program) }
    assert_equal "LUMA-V005", error.diagnostic.code
  end

  private

  def random_expr(rng, depth)
    return rng.rand(-3..9).to_s.sub(/\A-/, "") if depth.zero? || rng.rand < 0.2

    case rng.rand(7)
    when 0 then "-(#{random_expr(rng, depth - 1)})"
    when 1 then "(#{random_expr(rng, depth - 1)})"
    else
      op = %w[+ - * / %][rng.rand(5)]
      "#{random_expr(rng, depth - 1)} #{op} #{random_expr(rng, depth - 1)}"
    end
  end
end
