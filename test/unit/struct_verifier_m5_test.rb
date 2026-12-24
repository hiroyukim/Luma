# frozen_string_literal: true

require "minitest/autorun" unless defined?(Minitest::Test)
require "struct_helpers"
require "verifier_helpers"

# Issue #14(構造体)受け入れ条件: Verifierの拡張。構造体型を追跡し、不正な構造体命令・構造体表を拒否する。
# 根拠: compiler_blueprint 5節(Verifier)、3.4、ADR 0013(LUMA-V013 構造体表の不正、V002 オペランド、V012 型)。
class StructVerifierM5Test < Minitest::Test
  include StructHelpers
  include VerifierM4Helpers

  ST = Luma::Bytecode::StructType

  def user = ST.new(name: "User", fields: [["name", :String], ["age", :Int]])

  # 関数0は Int を返す。入口は CALL 0,0; HALT。constants: 0 => "s", 1 => 1, 2 => true
  def run_code(body, structs: [user], ret: :Int, params: [])
    prog = program(body + [ins(:RETURN)], constants: ["s", 1, true], functions: [fn(2, ret: ret, params: params)])
    prog = Luma::Bytecode::Program.new(**prog.to_h, structs: structs)
    code_of(prog)
  end

  def build = [ins(:CONST, 0), ins(:CONST, 1), ins(:NEW_STRUCT, 0)]

  def test_accepts_construct_and_get
    assert_nil run_code(build + [ins(:GET_FIELD, [0, 1])])
    assert_nil run_code(build + [ins(:GET_FIELD, [0, 0]), ins(:STR_BYTESIZE)])
    assert_nil run_code(build, ret: :User)
  end

  def test_rejects_wrong_field_argument_types_and_order
    assert_equal "LUMA-V012", run_code([ins(:CONST, 1), ins(:CONST, 0), ins(:NEW_STRUCT, 0), ins(:GET_FIELD, [0, 1])])
    assert_equal "LUMA-V012", run_code([ins(:CONST, 0), ins(:CONST, 2), ins(:NEW_STRUCT, 0), ins(:GET_FIELD, [0, 1])])
  end

  def test_rejects_stack_underflow
    assert_equal "LUMA-V003", run_code([ins(:CONST, 0), ins(:NEW_STRUCT, 0)])
    assert_equal "LUMA-V003", run_code([ins(:GET_FIELD, [0, 0])])
  end

  def test_rejects_get_field_on_wrong_type
    assert_equal "LUMA-V012", run_code([ins(:CONST, 1), ins(:GET_FIELD, [0, 1])])
    other = ST.new(name: "Other", fields: [["n", :Int]])
    assert_equal "LUMA-V012", run_code(build + [ins(:GET_FIELD, [1, 0])], structs: [user, other])
  end

  def test_get_field_result_type_is_checked
    assert_equal "LUMA-V012", run_code(build + [ins(:GET_FIELD, [0, 0])]) # String を Int として返す
  end

  def test_rejects_bad_operands
    [5, -1, nil].each { |operand| assert_equal "LUMA-V002", run_code(build.first(2) + [ins(:NEW_STRUCT, operand)]) }
  end

  def test_rejects_bad_get_field_operands
    [[0, 2], [3, 0], [-1, 0], [0, -1], 1, nil].each do |operand|
      assert_equal "LUMA-V002", run_code(build + [ins(:GET_FIELD, operand)]), operand.inspect
    end
  end

  def test_rejects_equality_on_struct_values
    assert_equal "LUMA-V012", run_code(build + build + [ins(:EQ)], ret: :Bool)
  end

  def test_rejects_invalid_struct_table
    assert_equal "LUMA-V013", run_code([ins(:CONST, 1)], structs: [user, user])
    assert_equal "LUMA-V013", run_code([ins(:CONST, 1)], structs: [ST.new(name: "Int", fields: [])])
    assert_equal "LUMA-V013", run_code([ins(:CONST, 1)], structs: [ST.new(name: "A", fields: [["x", :Nope]])])
    assert_equal "LUMA-V013",
                 run_code([ins(:CONST, 1)], structs: [ST.new(name: "A", fields: [["x", :Int], ["x", :Int]])])
    assert_equal "LUMA-V013", run_code([ins(:CONST, 1)], structs: [ST.new(name: "A", fields: [[1, :Int]])])
    assert_equal "LUMA-V013", run_code([ins(:CONST, 1)], structs: [ST.new(name: "", fields: [])])
  end

  def test_function_table_may_use_struct_types_only_if_declared
    top = [ins(:CONST, 0), ins(:CONST, 1), ins(:NEW_STRUCT, 0), ins(:CALL, [0, 1]), ins(:HALT)]
    body = [ins(:LOAD_LOCAL, 0), ins(:GET_FIELD, [0, 1]), ins(:RETURN)]
    make = lambda do |structs|
      prog = program(body, constants: ["s", 1], top: top, functions: [fn(top.length, params: [:User])])
      Luma::Bytecode::Program.new(**prog.to_h, structs: structs)
    end
    assert_nil code_of(make.call([user]))
    assert_equal "LUMA-V011", code_of(make.call([]))
  end

  def test_struct_in_branch_merge_requires_same_type
    other = ST.new(name: "Other", fields: [["n", :Int]])
    body = [ins(:CONST, 2), ins(:JUMP_IF_FALSE, 8), ins(:CONST, 0), ins(:CONST, 1), ins(:NEW_STRUCT, 0), ins(:JUMP, 10),
            ins(:CONST, 1), ins(:NEW_STRUCT, 1), ins(:POP)]
    assert_equal "LUMA-V008", run_code(body + [ins(:CONST, 1)], structs: [user, other])
  end

  def test_struct_constant_is_not_allowed
    prog = program([ins(:CONST, 0), ins(:RETURN)], constants: [Luma::StructValue.new("User", ["a", 1])],
                                                   functions: [fn(2, ret: :User)])
    prog = Luma::Bytecode::Program.new(**prog.to_h, structs: [user])
    assert_equal "LUMA-V002", code_of(prog)
  end
end
