# frozen_string_literal: true

require "m8_struct_ir_helpers"

# Issue #33 受け入れ条件2(構造体命令の型検証、Ref型のphi・SSA)。根拠: compiler_blueprint 7節(ObjRefと即値の区別)、
# ADR 0035 第3節(M013: Ref型と即値型の取り違え、M015: 構造体のフィールドの不一致。他の値の型の不一致はM008)、ADR 0028。
class MIRStructVerifierM8Test < Minitest::Test
  include SSAVerifierHelpers
  include M8StructIRHelpers

  def test_well_formed_struct_instructions_pass
    prog = program([block(0, [const(0), new_string(1), new_struct(2, [0, 1]), field_get(3, 2, 0)], ret(3))])
    assert_same prog, M::Verifier.new.verify(prog)
  end

  def test_nested_struct_passes
    prog = program([block(0, [const(0), new_string(1), new_struct(2, [0, 1]), new_struct(3, [2], type: @q),
                              field_get(4, 3, 0, type: @p, field: "p"), field_get(5, 4, 0)], ret(5))])
    assert_same prog, M::Verifier.new.verify(prog)
  end

  def test_returning_a_struct_from_an_int_function_is_m008
    prog = program([block(0, [const(0), new_string(1), new_struct(2, [0, 1])], ret(2))])
    assert_equal "LUMA-M008", code_of(prog)
  end

  def test_new_struct_with_an_immediate_result_type_is_m013
    assert_equal "LUMA-M013", code_of(program([block(0, [const(0), new_string(1), new_struct(2, [0, 1], type: @int)],
                                                     ret(2))]))
  end

  def test_new_struct_with_an_array_or_string_result_type_is_m013
    assert_equal "LUMA-M013", code_of(program([block(0, [const(0), new_string(1), new_struct(2, [0, 1], type: @str)],
                                                     ret(0))]))
  end

  def test_new_struct_field_of_the_wrong_type_is_m015
    prog = program([block(0, [const(0), const(1), new_struct(2, [0, 1])], ret(0))])
    assert_equal "LUMA-M015", code_of(prog)
  end

  def test_new_struct_with_too_few_or_too_many_fields_is_m015
    assert_equal "LUMA-M015", code_of(program([block(0, [const(0), new_struct(1, [0])], ret(0))]))
    assert_equal "LUMA-M015",
                 code_of(program([block(0, [const(0), new_string(1), new_struct(2, [0, 1, 1])], ret(0))]))
  end

  def test_nested_field_must_be_the_inner_struct_type_m015
    prog = program([block(0, [const(0), new_string(1), new_struct(2, [0, 1]), new_struct(3, [0], type: @q)], ret(0))])
    assert_equal "LUMA-M015", code_of(prog)
  end

  def test_field_get_of_a_non_struct_is_m013
    assert_equal "LUMA-M013", code_of(program([block(0, [const(0), field_get(1, 0, 0)], ret(1))]))
    assert_equal "LUMA-M013", code_of(program([block(0, [new_string(0), field_get(1, 0, 0)], ret(1))]))
  end

  def test_field_get_result_must_be_the_field_type_m015
    prog = program([block(0, [const(0), new_string(1), new_struct(2, [0, 1]), field_get(3, 2, 0, type: @bool)],
                          ret(0))])
    assert_equal "LUMA-M015", code_of(prog)
  end

  def test_field_get_index_out_of_range_or_mismatched_name_is_m015
    base = [const(0), new_string(1), new_struct(2, [0, 1])]
    assert_equal "LUMA-M015", code_of(program([block(0, base + [field_get(3, 2, 2)], ret(0))]))
    assert_equal "LUMA-M015", code_of(program([block(0, base + [field_get(3, 2, -1)], ret(0))]))
    assert_equal "LUMA-M015", code_of(program([block(0, base + [field_get(3, 2, 0, field: "name")], ret(0))]))
  end

  def test_arithmetic_on_a_struct_is_m013
    add = M::Binary.new(dest: value(3), type: @int, op: :add, left: value(2), right: value(0), span: @span)
    prog = program([block(0, [const(0), new_string(1), new_struct(2, [0, 1]), add], ret(3))])
    assert_equal "LUMA-M013", code_of(prog)
  end

  def test_concat_of_a_struct_part_is_m013
    concat = M::Concat.new(dest: value(3), type: @str, parts: [value(2)], span: @span)
    prog = program([block(0, [const(0), new_string(1), new_struct(2, [0, 1]), concat], ret(0))])
    assert_equal "LUMA-M013", code_of(prog)
  end

  def test_array_push_of_a_struct_into_an_int_array_is_m014
    arr = @types.id_of(:"Array[Int]")
    new_array = M::NewArray.new(dest: value(3), type: arr, elements: [], span: @span)
    push = M::ArrayPush.new(dest: value(4), type: @unit, array: value(3), value: value(2), span: @span)
    prog = program([block(0, [const(0), new_string(1), new_struct(2, [0, 1]), new_array, push], ret(0))])
    assert_equal "LUMA-M014", code_of(prog)
  end

  # --- SSA: phi・支配・分岐 ---
  def test_branch_on_a_struct_is_m008
    prog = program([block(0, [const(0), new_string(1), new_struct(2, [0, 1])], branch(2, 1, 1)),
                    block(1, [const(3)], ret(3))])
    assert_equal "LUMA-M008", code_of(prog)
  end

  def test_use_before_definition_is_m012
    prog = program([block(0, [const(0), new_string(1), field_get(3, 2, 0), new_struct(2, [0, 1])], ret(3))])
    assert_equal "LUMA-M012", code_of(prog)
  end

  def struct_phi_program(second)
    left = block(1, [const(4), new_string(5), new_struct(1, [4, 5])], jump(3))
    right = block(2, second == :struct ? [const(6), new_string(7), new_struct(2, [6, 7])] : [const(2)], jump(3))
    join = block(3, [phi(3, { 1 => 1, 2 => 2 }, type: @p), field_get(8, 3, 0)], ret(8))
    program([block(0, [const(0, type: @bool, value: true)], branch(0, 1, 2)), left, right, join])
  end

  def test_struct_phi_with_struct_inputs_passes
    prog = struct_phi_program(:struct)
    assert_same prog, M::Verifier.new.verify(prog)
  end

  def test_struct_phi_with_an_int_input_is_m008
    assert_equal "LUMA-M008", code_of(struct_phi_program(:int))
  end

  def test_ssa_dominance_applies_to_struct_values
    left = block(1, [const(5), new_string(6), new_struct(1, [5, 6])], jump(3))
    right = block(2, [const(7), new_string(8), new_struct(2, [7, 8])], jump(3))
    join = block(3, [field_get(3, 1, 0)], ret(3))
    prog = program([block(0, [const(0, type: @bool, value: true)], branch(0, 1, 2)), left, right, join])
    assert_equal "LUMA-M012", code_of(prog)
  end
end
