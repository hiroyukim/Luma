# frozen_string_literal: true

require "m8_array_ir_helpers"

# Issue #32 受け入れ条件2(Ref型のphi・SSAの支配、分岐条件)。根拠: ADR 0033 第2・3節、ADR 0028(M008〜M012)。
class MIRArraySSAVerifierM8Test < Minitest::Test
  include SSAVerifierHelpers
  include M8ArrayIRHelpers

  def test_branch_on_an_array_is_m008
    prog = program([block(0, [const(0), new_array(1, [0])], branch(1, 1, 1)), block(1, [const(2)], ret(2))])
    assert_equal "LUMA-M008", code_of(prog)
  end

  def test_use_before_definition_is_m012
    prog = program([block(0, [const(0), get(2, 1, 0), new_array(1, [0])], ret(2))])
    assert_equal "LUMA-M012", code_of(prog)
  end

  # Ref型(配列)のphi: 入力の型がphiの型と一致しなければ M008。一致すれば通る。
  def array_phi_program(second_type)
    cond = [const(0, type: @bool, value: true), const(5)]
    left = block(1, [new_array(1, [5])], jump(3))
    right = block(2, second_type == :array ? [new_array(2, [])] : [const(2)], jump(3))
    join = block(3, [phi(3, { 1 => 1, 2 => 2 }, type: @arr), get(4, 3, 5)], ret(4))
    program([block(0, cond, branch(0, 1, 2)), left, right, join])
  end

  def test_array_phi_with_array_inputs_passes
    prog = array_phi_program(:array)
    assert_same prog, M::Verifier.new.verify(prog)
  end

  def test_array_phi_with_an_int_input_is_m008
    assert_equal "LUMA-M008", code_of(array_phi_program(:int))
  end

  def test_ssa_dominance_applies_to_array_values
    left = block(1, [const(5), new_array(1, [5])], jump(3))
    right = block(2, [const(6), new_array(2, [6])], jump(3))
    join = block(3, [const(7), get(3, 1, 7)], ret(3))
    prog = program([block(0, [const(0, type: @bool, value: true)], branch(0, 1, 2)), left, right, join])
    assert_equal "LUMA-M012", code_of(prog)
  end
end
