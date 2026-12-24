# frozen_string_literal: true

require "minitest/autorun" unless defined?(Minitest::Test)
require "defer_helpers"
require "verifier_helpers"

# Issue #17: DEFER / DEFER_END と RES_OPEN / RES_CLOSE の検証。根拠: compiler_blueprint 5節(Verifier)、
# ADR 0020(LUMA-V016 deferの領域の不正、V002 オペランド、V003 スタック、V005 終端、V009 未初期化、V012 型)。
class DeferVerifierM6Test < Minitest::Test
  include DeferHelpers
  include VerifierM4Helpers

  # 関数0は入口の直後(命令2)から。constants: 0 => 1, 1 => true, 2 => "n"
  def build(body, ret: :Int, locals: 1)
    program(body, constants: [1, true, "n"], functions: [fn(2, ret: ret, locals: locals)])
  end

  def code(body, **) = code_of(build(body, **))

  # 2: DEFER 5 / 3: CONST 0 / 4: POP / 5: DEFER_END / 6: CONST 0 / 7: RETURN
  GOOD = [[:DEFER, 5], [:CONST, 0], [:POP], [:DEFER_END], [:CONST, 0], [:RETURN]].freeze

  def body_of(rows) = rows.map { |opcode, operand| ins(opcode, operand) }

  def test_accepts_a_well_formed_defer
    assert_nil code(body_of(GOOD))
  end

  def test_accepts_defer_with_values_on_the_stack_and_empty_body
    assert_nil code(body_of([[:CONST, 0], [:DEFER, 6], [:CONST, 0], [:POP], [:DEFER_END], [:RETURN]]))
    assert_nil code(body_of([[:DEFER, 3], [:DEFER_END], [:CONST, 0], [:RETURN]]))
  end

  def test_rejects_defer_operand_that_is_not_a_later_defer_end
    assert_equal "LUMA-V002", code(body_of([[:DEFER, 4], [:CONST, 0], [:POP], [:DEFER_END], [:CONST, 0], [:RETURN]]))
    assert_equal "LUMA-V002", code(body_of([[:DEFER, 2], [:CONST, 0], [:RETURN]]))
    assert_equal "LUMA-V002", code(body_of([[:DEFER, 99], [:CONST, 0], [:RETURN]]))
    assert_equal "LUMA-V002", code(body_of([[:DEFER, nil], [:DEFER_END], [:CONST, 0], [:RETURN]]))
    assert_equal "LUMA-V002", code(body_of([[:DEFER, [5, 1]], [:DEFER_END], [:CONST, 0], [:RETURN]]))
  end

  def test_rejects_return_halt_and_nested_defer_inside_a_body
    assert_equal "LUMA-V016", code(body_of([[:DEFER, 6], [:CONST, 0], [:RETURN], [:POP], [:DEFER_END], [:CONST, 0],
                                            [:RETURN]]))
    nested = [[:DEFER, 5], [:DEFER, 4], [:DEFER_END], [:DEFER_END], [:CONST, 0], [:RETURN]]
    assert_equal "LUMA-V016", code(body_of(nested))
    unwind = [[:DEFER, 6], [:CONST, 0], [:RETURN_UNWIND], [:POP], [:DEFER_END], [:CONST, 0], [:RETURN]]
    assert_equal "LUMA-V016", code(body_of(unwind))
  end

  def test_rejects_defer_end_without_a_defer
    assert_equal "LUMA-V016", code(body_of([[:DEFER_END], [:CONST, 0], [:RETURN]]))
  end

  def test_rejects_branches_into_or_out_of_a_body
    into = [[:CONST, 1], [:JUMP_IF_FALSE, 6], [:DEFER, 7], [:CONST, 0], [:POP], [:DEFER_END], [:CONST, 0], [:RETURN]]
    assert_equal "LUMA-V016", code(body_of(into))
    out = [[:DEFER, 5], [:CONST, 1], [:JUMP_IF_FALSE, 6], [:DEFER_END], [:CONST, 0], [:RETURN]]
    assert_equal "LUMA-V016", code(body_of(out))
  end

  def test_rejects_a_body_that_is_not_stack_neutral
    assert_equal "LUMA-V016", code(body_of([[:DEFER, 4], [:CONST, 0], [:DEFER_END], [:CONST, 0], [:RETURN]]))
  end

  def test_body_underflow_and_uninitialized_reads_use_the_usual_codes
    assert_equal "LUMA-V003", code(body_of([[:DEFER, 5], [:POP], [:CONST, 0], [:DEFER_END], [:CONST, 0], [:RETURN]]))
    reads = [[:DEFER, 5], [:LOAD_LOCAL, 0], [:POP], [:DEFER_END], [:CONST, 0], [:RETURN]]
    assert_equal "LUMA-V009", code(body_of(reads))
    init = [[:CONST, 0], [:STORE_LOCAL, 0]] + reads.map { |opcode, operand| [opcode, opcode == :DEFER ? 7 : operand] }
    assert_nil code(body_of(init))
  end

  def test_code_after_defer_end_must_not_fall_off_the_function
    assert_equal "LUMA-V005", code(body_of([[:CONST, 0], [:DEFER, 6], [:CONST, 0], [:POP], [:DEFER_END]]))
  end

  def test_branches_around_a_defer_are_accepted
    rows = [[:CONST, 1], [:JUMP_IF_FALSE, 6], [:DEFER, 5], [:DEFER_END], [:CONST, 0], [:RETURN]]
    assert_nil code(body_of(rows))
  end

  # 資源の命令の型(RES_OPEN: String -> Int、RES_CLOSE: Int -> Unit)。
  def test_resource_instructions_are_typed
    assert_nil code(body_of([[:CONST, 2], [:RES_OPEN], [:RETURN]]))
    assert_nil code(body_of([[:CONST, 0], [:RES_CLOSE], [:POP], [:CONST, 0], [:RETURN]]))
    assert_equal "LUMA-V012", code(body_of([[:CONST, 0], [:RES_OPEN], [:RETURN]]))
    assert_equal "LUMA-V012", code(body_of([[:CONST, 2], [:RES_CLOSE], [:POP], [:CONST, 0], [:RETURN]]))
    assert_equal "LUMA-V003", code(body_of([[:RES_OPEN], [:RETURN]]))
    assert_equal "LUMA-V002", code(body_of([[:CONST, 2], [:RES_OPEN, 1], [:RETURN]]))
  end

  def test_compiler_output_passes_the_verifier
    program = compile(defer_prog(ORDER, "log: Array[Int] = []\nwork(log)\n0"))
    assert_nil code_of(program)
    assert_includes program.instructions.map(&:opcode), :DEFER
    assert_includes program.instructions.map(&:opcode), :DEFER_END
  end
end
