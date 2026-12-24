# frozen_string_literal: true

require "minitest/autorun" unless defined?(Minitest::Test)
require "m4_helpers"
require "verifier_helpers"

# Issue #14 受け入れ条件4: Verifierの拡張。型(Int/Bool/Unit/String/Bytes)を追跡し、StringとBytesを混同する
# バイトコードを拒否する。根拠: compiler_blueprint 3.4、5節(Verifier)、ADR 0012。
class StringVerifierM5Test < Minitest::Test
  include M4Helpers
  include VerifierM4Helpers

  # --- Verifier(5節): 型を追跡し、StringとBytesを混同するバイトコードを拒否する
  def run_code(body, constants: ["s"])
    prog = program(body + [ins(:RETURN)], constants: constants, functions: [fn(2, ret: :Int)])
    code_of(prog)
  end

  def test_verifier_accepts_string_builtins
    body = [ins(:CONST, 0), ins(:STR_BYTESIZE)]
    assert_nil run_code(body)
    assert_nil run_code([ins(:CONST, 0), ins(:STR_TO_BYTES), ins(:BYTES_SIZE)])
    assert_nil run_code([ins(:CONST, 0), ins(:CONST, 0), ins(:CONCAT, 2), ins(:STR_SCALARS)])
  end

  def test_verifier_rejects_bytes_where_string_expected
    assert_equal "LUMA-V012", run_code([ins(:CONST, 0), ins(:STR_TO_BYTES), ins(:STR_BYTESIZE)])
    assert_equal "LUMA-V012", run_code([ins(:CONST, 0), ins(:STR_TO_BYTES), ins(:TO_S), ins(:STR_BYTESIZE)])
    assert_equal "LUMA-V012", run_code([ins(:CONST, 0), ins(:STR_TO_BYTES), ins(:CONST, 0), ins(:CONCAT, 2),
                                        ins(:STR_BYTESIZE)])
  end

  def test_verifier_rejects_string_where_bytes_expected
    assert_equal "LUMA-V012", run_code([ins(:CONST, 0), ins(:BYTES_SIZE)])
  end

  def test_verifier_rejects_int_where_string_expected
    assert_equal "LUMA-V012", run_code([ins(:CONST, 1), ins(:STR_BYTESIZE)], constants: ["s", 1])
    assert_equal "LUMA-V012", run_code([ins(:CONST, 1), ins(:CONST, 0), ins(:CONCAT, 2), ins(:STR_BYTESIZE)],
                                       constants: ["s", 1])
  end

  def test_verifier_rejects_string_in_arithmetic_and_condition
    assert_equal "LUMA-V012", run_code([ins(:CONST, 0), ins(:CONST, 0), ins(:ADD)])
    assert_equal "LUMA-V012", run_code([ins(:CONST, 0), ins(:NEG)])
    assert_equal "LUMA-V012", run_code([ins(:CONST, 0), ins(:JUMP_IF_FALSE, 4), ins(:CONST, 0), ins(:STR_BYTESIZE)])
  end

  def test_verifier_to_s_accepts_int_bool_unit
    assert_nil run_code([ins(:CONST, 1), ins(:TO_S), ins(:STR_BYTESIZE)], constants: ["s", 1])
    assert_nil run_code([ins(:CONST, 1), ins(:TO_S), ins(:STR_BYTESIZE)], constants: ["s", true])
    assert_nil run_code([ins(:CONST, 1), ins(:TO_S), ins(:STR_BYTESIZE)], constants: ["s", Luma::UNIT])
  end

  def test_verifier_stack_underflow_for_concat_and_unary
    assert_equal "LUMA-V003", run_code([ins(:CONST, 0), ins(:CONCAT, 2)])
    assert_equal "LUMA-V003", run_code([ins(:TO_S)])
  end

  def test_verifier_concat_operand_must_be_positive_integer
    assert_equal "LUMA-V002", run_code([ins(:CONST, 0), ins(:CONCAT, 0)])
    assert_equal "LUMA-V002", run_code([ins(:CONST, 0), ins(:CONCAT)])
    assert_equal "LUMA-V002", run_code([ins(:CONST, 0), ins(:CONCAT, "1")])
    assert_equal "LUMA-V002", run_code([ins(:CONST, 0), ins(:CONCAT, -1)])
  end

  def test_verifier_no_operand_for_string_instructions
    assert_equal "LUMA-V002", run_code([ins(:CONST, 0), ins(:STR_BYTESIZE, 1)])
  end

  def test_verifier_rejects_non_utf8_string_constant
    assert_equal "LUMA-V002", run_code([ins(:CONST, 0), ins(:STR_BYTESIZE)], constants: ["\xFF".b])
    assert_equal "LUMA-V002", run_code([ins(:CONST, 0), ins(:STR_BYTESIZE)], constants: ["\xFF"])
  end

  def test_verifier_merge_of_string_and_int_is_rejected
    body = [ins(:CONST, 1), ins(:JUMP_IF_FALSE, 6), ins(:CONST, 0), ins(:JUMP, 7), ins(:CONST, 2), ins(:RETURN)]
    # 2 CONST true / 3 JIF 6 / 4 CONST "s" / 5 JUMP 7 / 6 CONST 1 / 7 RETURN -- 型が違う合流
    prog = program(body, constants: ["s", true, 1], functions: [fn(2, ret: :Int)])
    assert_equal "LUMA-V008", code_of(prog)
  end

  def test_verifier_function_table_accepts_string_and_bytes_types
    body = [ins(:LOAD_LOCAL, 0), ins(:STR_BYTESIZE), ins(:RETURN)]
    top = [ins(:CONST, 0), ins(:CALL, [0, 1]), ins(:HALT)]
    prog = program(body, constants: ["s"], top: top, functions: [fn(3, params: [:String])])
    assert_nil code_of(prog)
    bad = program([ins(:LOAD_LOCAL, 0), ins(:BYTES_SIZE), ins(:RETURN)], constants: ["s"], top: top,
                                                                         functions: [fn(3, params: [:String])])
    assert_equal "LUMA-V012", code_of(bad)
  end

  def test_verifier_call_argument_type_string_vs_bytes
    top = [ins(:CONST, 0), ins(:STR_TO_BYTES), ins(:CALL, [0, 1]), ins(:HALT)]
    prog = program([ins(:CONST, 1), ins(:RETURN)], constants: ["s", 1], top: top,
                                                   functions: [fn(4, params: [:String])])
    assert_equal "LUMA-V012", code_of(prog)
  end

  def test_vm_rejects_bad_bytecode_before_running
    prog = program([ins(:CONST, 0), ins(:BYTES_SIZE), ins(:RETURN)], constants: ["s"], functions: [fn(2)])
    assert_raises(Luma::CompileError) { Luma::VM.new.run(prog) }
  end
end
