# frozen_string_literal: true

require "m8_enum_ir_helpers"

# Issue #34 受け入れ条件2(列挙型値のSSA: phi・支配・分岐)。根拠: ADR 0028(SSA検証器)、ADR 0039 第3節。
class MIREnumSSAVerifierM8Test < Minitest::Test
  include SSAVerifierHelpers
  include M8EnumIRHelpers

  # --- SSA: phi・支配・分岐 ---
  def test_branch_on_an_enum_is_m008
    prog = program([block(0, [new_variant(0, 2, [])], branch(0, 1, 1)), block(1, [const(1)], ret(1))])
    assert_equal "LUMA-M008", code_of(prog)
  end

  def test_use_before_definition_is_m012
    prog = program([block(0, [const(0), variant_test(2, 1, 0), new_variant(1, 0, [0])], ret(0))])
    assert_equal "LUMA-M012", code_of(prog)
  end

  def enum_phi_program(second)
    left = block(1, [const(4), new_variant(1, 0, [4])], jump(3))
    right = block(2, second == :enum ? [new_variant(2, 2, [])] : [const(2)], jump(3))
    join = block(3, [phi(3, { 1 => 1, 2 => 2 }, type: @shape), variant_field(8, 3, 0, 0)], ret(8))
    program([block(0, [const(0, type: @bool, value: true)], branch(0, 1, 2)), left, right, join])
  end

  def test_enum_phi_with_enum_inputs_passes
    prog = enum_phi_program(:enum)
    assert_same prog, M::Verifier.new.verify(prog)
  end

  def test_enum_phi_with_an_int_input_is_m008
    assert_equal "LUMA-M008", code_of(enum_phi_program(:int))
  end

  def test_ssa_dominance_applies_to_enum_values
    left = block(1, [const(5), new_variant(1, 0, [5])], jump(3))
    right = block(2, [new_variant(2, 2, [])], jump(3))
    join = block(3, [variant_test(3, 1, 0)], ret(3))
    prog = program([block(0, [const(0, type: @bool, value: true)], branch(0, 1, 2)), left, right, join])
    assert_equal "LUMA-M012", code_of(prog)
  end
end
