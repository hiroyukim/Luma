# frozen_string_literal: true

require "test_helper"
require "verifier_helpers"

# Issue #13 受け入れ条件2・6: 構造検査(分岐先・オペランド・関数表)。根拠: compiler_blueprint 5節、ADR 0011、diagnostics.md。
class VerifierStructureM4Test < Minitest::Test
  include LumaTestHelper
  include VerifierM4Helpers

  # 5節「JUMP: 命令境界のみ」: 関数の範囲外・負・非整数への分岐は拒否(V007)。
  def test_rejects_jump_out_of_range
    assert_equal "LUMA-V007", code_of(program([ins(:JUMP, 99), ins(:CONST, 0), ins(:RETURN)]))
    assert_equal "LUMA-V007", code_of(program([ins(:JUMP, -1), ins(:CONST, 0), ins(:RETURN)]))
    assert_equal "LUMA-V007", code_of(program([ins(:JUMP, 1.5), ins(:CONST, 0), ins(:RETURN)]))
    assert_equal "LUMA-V007", code_of(program([ins(:JUMP), ins(:CONST, 0), ins(:RETURN)]))
  end

  def test_rejects_jump_into_top_level_or_other_function
    assert_equal "LUMA-V007", code_of(program([ins(:JUMP, 0), ins(:CONST, 0), ins(:RETURN)]))
    two = [ins(:CONST, 0), ins(:RETURN), ins(:JUMP, 2), ins(:CONST, 0), ins(:RETURN)]
    assert_equal "LUMA-V007", code_of(program(two, functions: [fn(2), fn(4, name: "g")]))
  end

  def test_rejects_conditional_jump_out_of_range
    body = [ins(:CONST, 1), ins(:JUMP_IF_FALSE, 50), ins(:CONST, 0), ins(:RETURN)]
    assert_equal "LUMA-V007", code_of(program(body))
  end

  def test_rejects_local_slot_out_of_range
    assert_equal "LUMA-V002", code_of(program([ins(:LOAD_LOCAL, 1), ins(:RETURN)], functions: [fn(2, locals: 1)]))
    assert_equal "LUMA-V002", code_of(program([ins(:CONST, 0), ins(:STORE_LOCAL, -1), ins(:CONST, 0), ins(:RETURN)],
                                              functions: [fn(2, locals: 1)]))
    assert_equal "LUMA-V002", code_of(program([ins(:CONST, 0), ins(:STORE_LOCAL), ins(:CONST, 0), ins(:RETURN)],
                                              functions: [fn(2, locals: 1)]))
  end

  def test_rejects_call_to_unknown_function_or_bad_operand
    assert_equal "LUMA-V002", code_of(program([ins(:CONST, 0), ins(:RETURN)], top: [ins(:CALL, [3, 0]), ins(:HALT)]))
    assert_equal "LUMA-V002", code_of(program([ins(:CONST, 0), ins(:RETURN)], top: [ins(:CALL, 0), ins(:HALT)]))
    assert_equal "LUMA-V002", code_of(program([ins(:CONST, 0), ins(:RETURN)], top: [ins(:CALL), ins(:HALT)]))
  end

  def test_rejects_halt_in_function_and_return_in_top_level
    assert_equal "LUMA-V011", code_of(program([ins(:CONST, 0), ins(:HALT)]))
    assert_equal "LUMA-V011", code_of(program([ins(:CONST, 0), ins(:RETURN)], top: [ins(:CONST, 0), ins(:RETURN)],
                                                                              functions: [fn(2)]))
  end

  def test_rejects_malformed_function_table
    body = [ins(:CONST, 0), ins(:RETURN)]
    assert_equal "LUMA-V011", code_of(program(body, functions: [fn(0)])) # 入口が最初の命令
    assert_equal "LUMA-V011", code_of(program(body, functions: [fn(50)]))
    assert_equal "LUMA-V011", code_of(program(body, functions: [fn(2, params: [:Int], locals: 0)]))
    assert_equal "LUMA-V011", code_of(program(body, functions: [fn(2, ret: :Float)])) # M5でStringは既知の型になった
    assert_equal "LUMA-V011", code_of(program(body + body, functions: [fn(4), fn(2, name: "g")]))
  end

  def test_vm_refuses_to_run_invalid_function_bytecode
    error = assert_raises(Luma::CompileError) { Luma::VM.new.run(program([ins(:JUMP, 99)])) }
    assert_equal "LUMA-V007", error.diagnostic.code
  end

  def test_diagnostic_carries_span_of_offending_instruction
    prog = program([ins(:JUMP, 99), ins(:CONST, 0), ins(:RETURN)])
    error = assert_raises(Luma::CompileError) { Luma::Bytecode::Verifier.new.verify(prog) }
    assert_equal prog.spans[2], error.diagnostic.primary_span
  end
end
