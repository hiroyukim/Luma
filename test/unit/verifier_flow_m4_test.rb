# frozen_string_literal: true

require "test_helper"
require "verifier_helpers"

# Issue #13 受け入れ条件2・6: 流れ検査(合流の高さと型、ローカル初期化、CALL、戻り値)。根拠: compiler_blueprint 5節、ADR 0011。
class VerifierFlowM4Test < Minitest::Test
  include LumaTestHelper
  include VerifierM4Helpers

  def test_accepts_valid_function_with_branch_and_loop
    body = [
      ins(:CONST, 0), ins(:STORE_LOCAL, 0),                                  # 2,3: i = 1
      ins(:LOAD_LOCAL, 0), ins(:CONST, 0), ins(:LT),                         # 4,5,6
      ins(:JUMP_IF_FALSE, 13),                                               # 7
      ins(:LOAD_LOCAL, 0), ins(:CONST, 0), ins(:ADD), ins(:STORE_LOCAL, 0),  # 8..11
      ins(:JUMP, 4),                                                         # 12: 後ろ向きの分岐
      ins(:LOAD_LOCAL, 0), ins(:RETURN)                                      # 13,14
    ]
    assert_nil code_of(program(body, functions: [fn(2, locals: 1)]))
  end

  # 5節「JUMP_IF_FALSE: 両分岐で高さ整合」。直進側は高さ2、分岐側は高さ0で、命令6へ合流する。
  def test_rejects_merge_height_mismatch
    body = [ins(:CONST, 1), ins(:JUMP_IF_FALSE, 6), ins(:CONST, 0), ins(:CONST, 0), ins(:RETURN)]
    assert_equal "LUMA-V008", code_of(program(body))
  end

  # 5節「分岐合流の高さと型」。同じ高さでも、IntとBoolが合流する場合は拒否する。
  def test_rejects_merge_type_mismatch
    body = [ins(:CONST, 1), ins(:JUMP_IF_FALSE, 6), ins(:CONST, 0), ins(:JUMP, 7), ins(:CONST, 1), ins(:RETURN)]
    # 2 CONST true / 3 JIF 6 / 4 CONST 1 / 5 JUMP 7 / 6 CONST true / 7 RETURN
    assert_equal "LUMA-V008", code_of(program(body))
  end

  # 5節「ローカル初期化」: 未初期化の読み出しは禁止。
  def test_rejects_uninitialized_local_read
    assert_equal "LUMA-V009", code_of(program([ins(:LOAD_LOCAL, 0), ins(:RETURN)], functions: [fn(2, locals: 1)]))
  end

  def test_rejects_read_after_store_on_only_one_branch
    body = [ins(:CONST, 1), ins(:JUMP_IF_FALSE, 6), ins(:CONST, 0), ins(:STORE_LOCAL, 0),
            ins(:LOAD_LOCAL, 0), ins(:RETURN)]
    # 命令6(LOAD_LOCAL)へ分岐した側はローカル0が未初期化のまま
    assert_equal "LUMA-V009", code_of(program(body, functions: [fn(2, locals: 1)]))
  end

  def test_accepts_read_of_parameter
    body = [ins(:LOAD_LOCAL, 0), ins(:RETURN)]
    prog = program(body, functions: [fn(3, params: [:Int])], top: [ins(:CONST, 0), ins(:CALL, [0, 1]), ins(:HALT)])
    assert_nil code_of(prog)
  end

  # 5節「CALL function,argc」: 引数個数は関数の定義と一致する。
  def test_rejects_call_argument_count_mismatch
    top = [ins(:CONST, 0), ins(:CALL, [0, 1]), ins(:HALT)]
    assert_equal "LUMA-V010", code_of(program([ins(:CONST, 0), ins(:RETURN)], top: top))
  end

  def test_rejects_call_argument_type_mismatch
    top = [ins(:CONST, 1), ins(:CALL, [0, 1]), ins(:HALT)] # Boolを渡す
    body = [ins(:LOAD_LOCAL, 0), ins(:RETURN)]
    assert_equal "LUMA-V012", code_of(program(body, functions: [fn(3, params: [:Int])], top: top))
  end

  def test_rejects_call_with_too_few_values_on_stack
    top = [ins(:CALL, [0, 1]), ins(:HALT)]
    assert_equal "LUMA-V003", code_of(program([ins(:LOAD_LOCAL, 0), ins(:RETURN)],
                                              functions: [fn(2, params: [:Int])], top: top))
  end

  # 5節「RETURN: [value] → caller」と戻り値の検査。
  def test_rejects_return_with_extra_values
    assert_equal "LUMA-V004", code_of(program([ins(:CONST, 0), ins(:CONST, 0), ins(:RETURN)]))
  end

  def test_rejects_return_with_empty_stack
    assert_equal "LUMA-V003", code_of(program([ins(:RETURN)]))
  end

  def test_rejects_return_of_wrong_type
    assert_equal "LUMA-V012", code_of(program([ins(:CONST, 1), ins(:RETURN)]))
  end

  def test_rejects_function_falling_off_its_end
    assert_equal "LUMA-V005", code_of(program([ins(:CONST, 0)]))
    two = [ins(:CONST, 0), ins(:RETURN), ins(:CONST, 0)]
    assert_equal "LUMA-V005", code_of(program(two, functions: [fn(2), fn(4, name: "g")]))
  end

  def test_rejects_non_bool_condition
    body = [ins(:CONST, 0), ins(:JUMP_IF_FALSE, 4), ins(:CONST, 0), ins(:RETURN)]
    assert_equal "LUMA-V012", code_of(program(body))
  end

  def test_rejects_arithmetic_on_bool
    assert_equal "LUMA-V012", code_of(program([ins(:CONST, 1), ins(:NEG), ins(:RETURN)]))
    assert_equal "LUMA-V012", code_of(program([ins(:CONST, 0), ins(:CONST, 1), ins(:ADD), ins(:RETURN)]))
  end

  def test_unreachable_code_after_return_is_accepted
    assert_nil code_of(program([ins(:CONST, 0), ins(:RETURN), ins(:ADD), ins(:RETURN)]))
  end

  def test_infinite_loop_is_not_invalid
    assert_nil code_of(program([ins(:JUMP, 2)]))
  end
end
