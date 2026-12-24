# frozen_string_literal: true

require "ssa_verifier_helpers"

# Issue #27 受け入れ条件2(SSA検証器: 使用の支配、型)。根拠: compiler_blueprint 6節、ADR 0028 第4節(M004・M008・M012)。
class SSAVerifierDominanceM8Test < Minitest::Test
  include SSAVerifierHelpers

  def test_use_not_dominated_by_definition_is_m012
    assert_equal "LUMA-M012", code_of(diamond([], join_ret: 1)), "bb1だけで定義した値をbb3で使う"
  end

  def test_use_before_definition_in_same_block_is_m012
    use = M::Unary.new(dest: value(1), type: @int, op: :neg, source: value(2), span: @span)
    assert_equal "LUMA-M012", code_of(program([block(0, [use, const(2)], ret(1))]))
  end

  def test_phi_source_must_dominate_its_predecessor_m012
    assert_equal "LUMA-M012", code_of(diamond([phi(3, { 1 => 2, 2 => 2 })])), "bb1からの辺にbb2の値は使えない"
  end

  def test_use_of_never_defined_value_is_m004
    assert_equal "LUMA-M004", code_of(program([block(0, [], ret(9))]))
    assert_equal "LUMA-M004", code_of(diamond([phi(3, { 1 => 1, 2 => 9 })]))
  end

  def test_phi_type_mismatch_is_m008
    assert_equal "LUMA-M008", code_of(diamond([phi(3, { 1 => 1, 2 => 0 })])), "Boolの値をInt型のphiに"
  end
end
