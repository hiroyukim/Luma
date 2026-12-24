# frozen_string_literal: true

require "minitest/autorun" unless defined?(Minitest::Test)
require "array_helpers"
require "verifier_helpers"

# Issue #14(Array)受け入れ条件: Verifierの拡張。配列型を追跡し、不正な配列命令・配列型表を拒否する。
# 根拠: compiler_blueprint 5節(Verifier)、3.4、ADR 0017(LUMA-V014 配列型表、V002 オペランド、V003 不足、V012 型)。
class ArrayVerifierM5Test < Minitest::Test
  include ArrayHelpers
  include VerifierM4Helpers

  AINT = :"Array[Int]"

  # constants: 0 => 1(Int), 1 => true, 2 => "s"。関数0は ret を返す。
  def run_code(body, ret: :Int, tables: [AINT], structs: [], params: [])
    prog = program(body + [ins(:RETURN)], constants: [1, true, "s"], functions: [fn(2, ret: ret, params: params)])
    prog = Luma::Bytecode::Program.new(**prog.to_h, array_types: tables, structs: structs)
    code_of(prog)
  end

  def two = [ins(:CONST, 0), ins(:CONST, 0), ins(:NEW_ARRAY, [0, 2])]

  def unit_to_int = [ins(:POP), ins(:CONST, 0)]

  def test_accepts_construct_and_index
    assert_nil run_code(two + [ins(:CONST, 0), ins(:INDEX_GET)])
    assert_nil run_code([ins(:NEW_ARRAY, [0, 0])], ret: AINT)
    assert_nil run_code(two, ret: AINT)
  end

  def test_accepts_push_and_set
    assert_nil run_code(two + [ins(:CONST, 0), ins(:ARRAY_PUSH)] + unit_to_int)
    assert_nil run_code(two + [ins(:CONST, 0), ins(:CONST, 0), ins(:ARRAY_SET)] + unit_to_int)
  end

  def test_array_value_cannot_be_returned_as_int
    assert_equal "LUMA-V012", run_code(two)
  end

  def test_new_array_operand_errors
    assert_equal "LUMA-V002", run_code([ins(:NEW_ARRAY, [1, 0])], ret: AINT)
    assert_equal "LUMA-V002", run_code([ins(:NEW_ARRAY, [-1, 0])], ret: AINT)
    assert_equal "LUMA-V002", run_code([ins(:NEW_ARRAY, [0, -1])], ret: AINT)
    assert_equal "LUMA-V002", run_code([ins(:NEW_ARRAY, 0)], ret: AINT)
    assert_equal "LUMA-V002", run_code([ins(:NEW_ARRAY, nil)], ret: AINT)
    assert_equal "LUMA-V002", run_code([ins(:NEW_ARRAY, [0, "1"])], ret: AINT)
  end

  def test_new_array_underflow_and_element_type
    assert_equal "LUMA-V003", run_code([ins(:CONST, 0), ins(:NEW_ARRAY, [0, 2])], ret: AINT)
    assert_equal "LUMA-V012", run_code([ins(:CONST, 0), ins(:CONST, 1), ins(:NEW_ARRAY, [0, 2])], ret: AINT)
    assert_equal "LUMA-V012", run_code([ins(:CONST, 2), ins(:NEW_ARRAY, [0, 1])], ret: AINT)
  end

  def test_index_get_checks_operands
    assert_equal "LUMA-V012", run_code(two + [ins(:CONST, 1), ins(:INDEX_GET)])
    assert_equal "LUMA-V012", run_code([ins(:CONST, 0), ins(:CONST, 0), ins(:INDEX_GET)])
    assert_equal "LUMA-V003", run_code([ins(:CONST, 0), ins(:INDEX_GET)])
    assert_equal "LUMA-V012", run_code(two + [ins(:CONST, 0), ins(:INDEX_GET)], ret: :Bool)
  end

  def test_push_checks_value_type_and_leaves_unit
    assert_equal "LUMA-V012", run_code(two + [ins(:CONST, 1), ins(:ARRAY_PUSH)] + unit_to_int)
    assert_equal "LUMA-V003", run_code([ins(:CONST, 0), ins(:ARRAY_PUSH)])
    assert_equal "LUMA-V012", run_code(two + [ins(:CONST, 0), ins(:ARRAY_PUSH)]) # 結果はUnitで、Intではない
  end

  def test_set_checks_index_and_value_types
    assert_equal "LUMA-V012", run_code(two + [ins(:CONST, 1), ins(:CONST, 0), ins(:ARRAY_SET)] + unit_to_int)
    assert_equal "LUMA-V012", run_code(two + [ins(:CONST, 0), ins(:CONST, 1), ins(:ARRAY_SET)] + unit_to_int)
  end

  def test_set_operand_shape_errors
    assert_equal "LUMA-V012", run_code(two + [ins(:CONST, 0), ins(:ARRAY_SET)]) # 添字の位置に配列
    assert_equal "LUMA-V003", run_code([ins(:CONST, 0), ins(:CONST, 0), ins(:ARRAY_SET)])
  end

  def test_array_equality_is_rejected
    assert_equal "LUMA-V012", run_code(two + two + [ins(:EQ), ins(:POP), ins(:CONST, 0)])
  end

  def test_array_table_errors
    assert_equal "LUMA-V014", run_code([ins(:CONST, 0)], tables: [:Int])
    assert_equal "LUMA-V014", run_code([ins(:CONST, 0)], tables: [:"Array[Nope]"])
    assert_equal "LUMA-V014", run_code([ins(:CONST, 0)], tables: ["Array[Int]"])
    assert_equal "LUMA-V014", run_code([ins(:CONST, 0)], tables: [:"Array[]"])
    assert_equal "LUMA-V014", run_code([ins(:CONST, 0)], tables: [:"Array[Array[Nope]]"])
    assert_nil run_code([ins(:CONST, 0)], tables: [:"Array[Array[Int]]", :"Array[String]"])
  end

  def test_array_of_struct_requires_a_known_struct
    user = Luma::Bytecode::StructType.new(name: "User", fields: [["n", :Int]])
    assert_nil run_code([ins(:CONST, 0)], tables: [:"Array[User]"], structs: [user])
    assert_equal "LUMA-V014", run_code([ins(:CONST, 0)], tables: [:"Array[User]"])
  end

  def test_function_and_struct_types_may_be_arrays
    nested = :"Array[Array[Int]]"
    assert_nil run_code([ins(:NEW_ARRAY, [1, 0])], ret: nested, tables: [AINT, nested])
    user = Luma::Bytecode::StructType.new(name: "User", fields: [["xs", AINT]])
    assert_nil run_code([ins(:CONST, 0)], structs: [user])
    bad = Luma::Bytecode::StructType.new(name: "User", fields: [["xs", :"Array[Nope]"]])
    assert_equal "LUMA-V013", run_code([ins(:CONST, 0)], structs: [bad])
    assert_equal "LUMA-V011", run_code([ins(:CONST, 0)], params: [:"Array[Nope]"])
  end

  def test_branch_merge_requires_same_array_type
    body = [ins(:CONST, 1), ins(:JUMP_IF_FALSE, 6), ins(:NEW_ARRAY, [0, 0]), ins(:JUMP, 7), ins(:NEW_ARRAY, [1, 0])]
    assert_equal "LUMA-V008", run_code(body, ret: AINT, tables: [AINT, :"Array[Bool]"])
    assert_nil run_code(body, ret: AINT, tables: [AINT, AINT])
  end

  def test_compiled_programs_verify
    ["def main: Int\n  xs = [1, 2]\n  xs.push(3)\n  xs.set(0, 1)\n  xs[0]\nend\n",
     "def main: Int\n  g = [[1], [2]]\n  g[0][0]\nend\n"].each do |text|
      Luma::Bytecode::Verifier.new.verify(compile(text))
    end
  end
end
