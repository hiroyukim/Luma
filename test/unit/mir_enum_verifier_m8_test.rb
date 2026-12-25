# frozen_string_literal: true

require "m8_enum_ir_helpers"

# Issue #34 受け入れ条件2(列挙型命令の型検証: M013 Ref型と即値型の取り違え)。根拠: compiler_blueprint 7節(ObjRefと即値の区別)、
# ADR 0039 第3節(M013。他の値の型の不一致はM008)。
class MIREnumVerifierM8Test < Minitest::Test
  include SSAVerifierHelpers
  include M8EnumIRHelpers

  def test_well_formed_enum_instructions_pass
    prog = program([block(0, [const(0), new_variant(1, 0, [0]), variant_test(2, 1, 0), variant_field(3, 1, 0, 0)],
                          ret(3))])
    assert_same prog, M::Verifier.new.verify(prog)
  end

  def test_nullary_and_two_field_constructors_pass
    prog = program([block(0, [const(0), const(1), new_variant(2, 1, [0, 1]), new_variant(3, 2, []),
                              variant_field(4, 2, 1, 1)], ret(4))])
    assert_same prog, M::Verifier.new.verify(prog)
  end

  def test_returning_an_enum_from_an_int_function_is_m008
    assert_equal "LUMA-M008", code_of(program([block(0, [new_variant(0, 2, [])], ret(0))]))
  end

  # --- M013: Ref型と即値型の取り違え ---
  def test_new_variant_with_an_immediate_or_other_ref_result_type_is_m013
    assert_equal "LUMA-M013", code_of(program([block(0, [const(0), new_variant(1, 0, [0], type: @int)], ret(0))]))
    assert_equal "LUMA-M013", code_of(program([block(0, [const(0), new_variant(1, 0, [0], type: @str)], ret(0))]))
  end

  def test_is_variant_of_a_non_enum_is_m013
    assert_equal "LUMA-M013", code_of(program([block(0, [const(0), variant_test(1, 0, 0)], ret(0))]))
    assert_equal "LUMA-M013", code_of(program([block(0, [new_string(0), variant_test(1, 0, 0)], ret(0))]))
  end

  def test_variant_field_of_a_non_enum_is_m013
    assert_equal "LUMA-M013", code_of(program([block(0, [const(0), variant_field(1, 0, 0, 0)], ret(1))]))
  end

  def test_arithmetic_on_an_enum_is_m013
    add = M::Binary.new(dest: value(2), type: @int, op: :add, left: value(1), right: value(0), span: @span)
    prog = program([block(0, [const(0), new_variant(1, 0, [0]), add], ret(2))])
    assert_equal "LUMA-M013", code_of(prog)
  end

  def test_concat_of_an_enum_part_is_m013
    concat = M::Concat.new(dest: value(2), type: @str, parts: [value(1)], span: @span)
    prog = program([block(0, [const(0), new_variant(1, 0, [0]), concat], ret(0))])
    assert_equal "LUMA-M013", code_of(prog)
  end

  # --- M016: コンストラクタ・フィールドの不一致 ---
end
