# frozen_string_literal: true

require "m8_array_ir_helpers"

# Issue #32 受け入れ条件2(配列命令の型検証、Ref型のphi・SSA)。根拠: compiler_blueprint 7節(ObjRefと即値の区別)、
# ADR 0033 第3節(M013: Ref型と即値型の取り違え、M014: 配列の要素型の不一致。他の値の型の不一致はM008)。
class MIRArrayVerifierM8Test < Minitest::Test
  include SSAVerifierHelpers
  include M8ArrayIRHelpers

  def test_well_formed_array_instructions_pass
    prog = program([block(0, [const(0), new_array(1, [0, 0]), push(2, 1, 0), set(3, 1, 0, 0), get(4, 1, 0)], ret(4))])
    assert_same prog, M::Verifier.new.verify(prog)
  end

  def test_nested_array_passes
    prog = program([block(0, [const(0), new_array(1, [0]), new_array(2, [1], type: @arr2), get(3, 2, 0, type: @arr),
                              get(4, 3, 0)], ret(4))])
    assert_same prog, M::Verifier.new.verify(prog)
  end

  def test_returning_an_array_from_an_int_function_is_m008
    assert_equal "LUMA-M008", code_of(program([block(0, [new_array(0, [])], ret(0))]))
  end

  def test_new_array_with_an_immediate_result_type_is_m013
    assert_equal "LUMA-M013", code_of(program([block(0, [new_array(0, [], type: @int)], ret(0))]))
  end

  def test_new_array_with_a_string_result_type_is_m013
    assert_equal "LUMA-M013", code_of(program([block(0, [new_array(0, [], type: @str)], ret(0))]))
  end

  def test_new_array_element_of_the_wrong_type_is_m014
    prog = program([block(0, [new_string(0), new_array(1, [0]), get(2, 1, 0)], ret(2))])
    assert_equal "LUMA-M014", code_of(prog)
  end

  def test_nested_array_element_must_be_the_inner_array_type
    prog = program([block(0, [const(0), new_array(1, [0], type: @arr2), get(2, 1, 0, type: @arr)], ret(0))])
    assert_equal "LUMA-M014", code_of(prog)
  end

  def test_array_get_of_a_non_array_is_m013
    assert_equal "LUMA-M013", code_of(program([block(0, [const(0), get(1, 0, 0)], ret(1))]))
    assert_equal "LUMA-M013", code_of(program([block(0, [new_string(0), const(1), get(2, 0, 1)], ret(2))]))
  end

  def test_array_get_result_must_be_the_element_type_m014
    prog = program([block(0, [const(0), new_array(1, [0]), get(2, 1, 0, type: @bool)], ret(0))])
    assert_equal "LUMA-M014", code_of(prog)
  end

  def test_array_get_index_must_be_int_m008
    prog = program([block(0, [const(0), new_array(1, [0]), const(2, type: @bool, value: true), get(3, 1, 2)], ret(3))])
    assert_equal "LUMA-M008", code_of(prog)
  end

  def test_push_of_the_wrong_element_type_is_m014
    prog = program([block(0, [const(0), new_array(1, [0]), new_string(2), push(3, 1, 2)], ret(0))])
    assert_equal "LUMA-M014", code_of(prog)
  end

  def test_set_of_the_wrong_element_type_is_m014
    prog = program([block(0, [const(0), new_array(1, [0]), new_string(2), set(3, 1, 0, 2)], ret(0))])
    assert_equal "LUMA-M014", code_of(prog)
  end

  def test_set_index_must_be_int_m008
    prog = program([block(0, [const(0), new_array(1, [0]), new_string(2), set(3, 1, 2, 0)], ret(0))])
    assert_equal "LUMA-M008", code_of(prog)
  end

  def test_push_and_set_results_must_be_unit_m008
    assert_equal "LUMA-M008",
                 code_of(program([block(0, [const(0), new_array(1, [0]), push(2, 1, 0, type: @int)], ret(2))]))
    assert_equal "LUMA-M008",
                 code_of(program([block(0, [const(0), new_array(1, [0]), set(2, 1, 0, 0, type: @int)], ret(2))]))
  end

  def test_arithmetic_on_an_array_is_m013
    add = M::Binary.new(dest: value(3), type: @int, op: :add, left: value(1), right: value(0), span: @span)
    assert_equal "LUMA-M013", code_of(program([block(0, [const(0), new_array(1, [0]), add], ret(3))]))
  end

  def test_concat_of_an_array_part_is_m013
    concat = M::Concat.new(dest: value(2), type: @str, parts: [value(1)], span: @span)
    assert_equal "LUMA-M013", code_of(program([block(0, [const(0), new_array(1, [0]), concat], ret(0))]))
  end
end
