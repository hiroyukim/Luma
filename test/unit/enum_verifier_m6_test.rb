# frozen_string_literal: true

require "minitest/autorun" unless defined?(Minitest::Test)
require "enum_helpers"
require "verifier_helpers"
require "lbc_helpers"

# Issue #16 受け入れ条件: バイトコードの検証(列挙型表、NEW_VARIANT / IS_VARIANT / GET_VARIANT_FIELD)と、
# 検証済みでも不正な変種を読んだ場合のtrap。根拠: compiler_blueprint 5節(Verifier)、ADR 0018
# (LUMA-V015 列挙型表の不正、V002 オペランド、V003 スタック、V012 型、R004 変種の不一致)。
class EnumVerifierM6Test < Minitest::Test
  include EnumHelpers
  include VerifierM4Helpers
  include LbcHelpers

  ET = Luma::Bytecode::EnumType

  def shape
    ET.new(name: "Shape", variants: [["Circle", [:Int]], ["Rect", %i[Int Int]], ["Empty", []]])
  end

  # 関数0は ret を返す。constants: 0 => 1, 1 => true
  def build(body, enums: [shape], ret: :Int, structs: [])
    prog = program(body + [ins(:RETURN)], constants: [1, true], functions: [fn(2, ret: ret)])
    Luma::Bytecode::Program.new(**prog.to_h, enums: enums, structs: structs)
  end

  def code(body, **) = code_of(build(body, **))

  def circle = [ins(:CONST, 0), ins(:NEW_VARIANT, [0, 0])]

  def test_accepts_construct_test_and_read
    assert_nil code(circle, ret: :Shape)
    assert_nil code(circle + [ins(:IS_VARIANT, [0, 0])], ret: :Bool)
    assert_nil code(circle + [ins(:GET_VARIANT_FIELD, [0, 0, 0])])
    assert_nil code([ins(:NEW_VARIANT, [0, 2])], ret: :Shape)
    assert_nil code([ins(:CONST, 0), ins(:CONST, 0), ins(:NEW_VARIANT, [0, 1]), ins(:GET_VARIANT_FIELD, [0, 1, 1])])
  end

  def test_rejects_wrong_payload_types_and_underflow
    assert_equal "LUMA-V012", code([ins(:CONST, 1), ins(:NEW_VARIANT, [0, 0])], ret: :Shape)
    assert_equal "LUMA-V003", code([ins(:NEW_VARIANT, [0, 0])], ret: :Shape)
    assert_equal "LUMA-V003", code([ins(:CONST, 0), ins(:NEW_VARIANT, [0, 1])], ret: :Shape)
    assert_equal "LUMA-V003", code([ins(:IS_VARIANT, [0, 0])], ret: :Bool)
    assert_equal "LUMA-V003", code([ins(:GET_VARIANT_FIELD, [0, 0, 0])])
  end

  def test_rejects_operations_on_the_wrong_type
    assert_equal "LUMA-V012", code([ins(:CONST, 0), ins(:IS_VARIANT, [0, 0])], ret: :Bool)
    assert_equal "LUMA-V012", code([ins(:CONST, 0), ins(:GET_VARIANT_FIELD, [0, 0, 0])])
    other = ET.new(name: "Other", variants: [["Z", []]])
    assert_equal "LUMA-V012", code(circle + [ins(:IS_VARIANT, [1, 0])], enums: [shape, other], ret: :Bool)
  end

  def test_result_type_of_get_variant_field_is_checked
    assert_equal "LUMA-V012", code(circle + [ins(:GET_VARIANT_FIELD, [0, 0, 0])], ret: :Bool)
  end

  def test_rejects_bad_operands
    [[5, 0], [0, 7], [-1, 0], [0, -1], 3, nil, [0], "x"].each do |operand|
      assert_equal "LUMA-V002", code([ins(:NEW_VARIANT, operand)], ret: :Shape), "NEW_VARIANT #{operand.inspect}"
      assert_equal "LUMA-V002", code(circle + [ins(:IS_VARIANT, operand)], ret: :Bool), "IS_VARIANT #{operand.inspect}"
    end
    [[0, 0, 1], [0, 0, -1], [0, 9, 0], [9, 0, 0], [0, 0], 1, nil].each do |operand|
      assert_equal "LUMA-V002", code(circle + [ins(:GET_VARIANT_FIELD, operand)]),
                   "GET_VARIANT_FIELD #{operand.inspect}"
    end
  end

  def test_rejects_invalid_enum_tables
    bad = {
      "empty name" => ET.new(name: "", variants: []),
      "builtin name" => ET.new(name: "Int", variants: []),
      "variants not list" => ET.new(name: "E", variants: 1),
      "variant malformed" => ET.new(name: "E", variants: [["A"]]),
      "variant name not string" => ET.new(name: "E", variants: [[1, []]]),
      "duplicate variant" => ET.new(name: "E", variants: [["A", []], ["A", []]]),
      "unknown payload type" => ET.new(name: "E", variants: [["A", [:Nope]]]),
      "payload not list" => ET.new(name: "E", variants: [["A", :Int]])
    }
    bad.each { |name, enum| assert_equal "LUMA-V015", code([ins(:CONST, 0)], enums: [enum]), name }
    assert_equal "LUMA-V015", code([ins(:CONST, 0)], enums: [shape, shape]), "duplicate enum"
    clash = Luma::Bytecode::StructType.new(name: "Shape", fields: [])
    assert_equal "LUMA-V015", code([ins(:CONST, 0)], structs: [clash]), "struct name clash"
  end

  def test_enum_and_struct_types_may_refer_to_each_other
    box = Luma::Bytecode::StructType.new(name: "Box", fields: [["s", :Shape]])
    rec = ET.new(name: "L", variants: [["Nil", []], ["Cons", %i[Int L]]])
    assert_nil code([ins(:CONST, 0)], enums: [shape, rec], structs: [box])
  end

  def test_enum_values_are_not_comparable
    body = circle + circle + [ins(:EQ)]
    assert_equal "LUMA-V012", code(body, ret: :Bool)
  end

  # 分岐の合流で、列挙型が違えばスタックの型が一致せず V008(構造体・配列と同じ規則)。
  def test_branch_merge_requires_the_same_enum_type
    one = ET.new(name: "One", variants: [["A", []]])
    two = ET.new(name: "Two", variants: [["B", []]])
    body = [ins(:CONST, 1), ins(:JUMP_IF_FALSE, 6), ins(:NEW_VARIANT, [0, 0]), ins(:JUMP, 7),
            ins(:NEW_VARIANT, [1, 0])]
    assert_equal "LUMA-V008", code(body, enums: [one, two], ret: :One)
    same = [ins(:CONST, 1), ins(:JUMP_IF_FALSE, 6), ins(:NEW_VARIANT, [0, 0]), ins(:JUMP, 7), ins(:NEW_VARIANT, [0, 0])]
    assert_nil code(same, enums: [one, two], ret: :One)
  end
end
