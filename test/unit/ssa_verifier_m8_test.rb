# frozen_string_literal: true

require "ssa_verifier_helpers"

# Issue #27 受け入れ条件2(SSA検証器: 一意定義・使用の支配・phiと前任ブロックの対応)。
# 根拠: compiler_blueprint 6節、CLAUDE.md 第7節、ADR 0028 第4節(LUMA-M009〜M012。一意定義は既存の M005)。
# 壊したSSAを手で組み立てて、codeとSpanを確かめる。
class SSAVerifierM8Test < Minitest::Test
  include SSAVerifierHelpers

  def test_valid_diamond_with_phi_passes
    prog = diamond([phi(3, { 1 => 1, 2 => 2 })])
    assert_same prog, M::Verifier.new.verify(prog)
  end

  def test_valid_loop_with_back_edge_phi_passes
    prog = program([block(0, [const(0, value: 0), const(1, value: 3)], jump(1)),
                    block(1, [phi(2, { 0 => 0, 2 => 5 }), M::Binary.new(dest: value(3), type: @bool, op: :lt,
                                                                        left: value(2), right: value(1), span: @span)],
                          branch(3, 2, 3)),
                    block(2, [const(4, value: 1), M::Binary.new(dest: value(5), type: @int, op: :add,
                                                                left: value(2), right: value(4), span: @span)],
                          jump(1)),
                    block(3, [], ret(2))])
    assert_same prog, M::Verifier.new.verify(prog)
  end

  def test_duplicate_definition_is_m005
    assert_equal "LUMA-M005", code_of(program([block(0, [const(0), const(0)], ret(0))]))
    assert_equal "LUMA-M005", code_of(diamond([phi(1, { 1 => 1, 2 => 2 })]))
  end

  def test_load_and_store_local_are_rejected_in_ssa_as_m009
    local = Luma::SymbolId.new(1)
    load = M::LoadLocal.new(dest: value(0), type: @int, local: local, span: @span)
    store = M::StoreLocal.new(local: local, source: value(0), span: @span)
    locals = [Luma::HIR::Local.new(symbol: local, name: "x", type: @int)]
    assert_equal "LUMA-M009", code_of(program([block(0, [load], ret(0))], locals: locals))
    assert_equal "LUMA-M009", code_of(program([block(0, [const(0), store], ret(0))], locals: locals))
  end

  def test_phi_in_mutable_form_is_m009
    prog = program([block(0, [const(0)], ret(0))])
    function = prog.functions.first.with(form: :locals, blocks: [block(0, [phi(0, {})], ret(0))])
    bad = M::Program.new(types: @types, functions: [function], main: function.symbol, span: @span)
    assert_equal "LUMA-M009", code_of(bad)
  end

  def test_phi_missing_a_predecessor_is_m010
    assert_equal "LUMA-M010", code_of(diamond([phi(3, { 1 => 1 })]))
  end

  def test_phi_with_an_extra_non_predecessor_is_m010
    assert_equal "LUMA-M010", code_of(diamond([phi(3, { 1 => 1, 2 => 2, 0 => 0 })]))
  end

  def test_phi_after_a_non_phi_instruction_is_m011
    assert_equal "LUMA-M011", code_of(diamond([const(4), phi(3, { 1 => 1, 2 => 2 })]))
  end

  def test_phi_in_the_entry_block_is_m011
    assert_equal "LUMA-M011", code_of(program([block(0, [phi(0, {})], ret(0))]))
  end

  def test_param_must_name_a_parameter_m007
    other = Luma::SymbolId.new(7)
    param = M::Param.new(dest: value(0), type: @int, local: other, span: @span)
    assert_equal "LUMA-M007", code_of(program([block(0, [param], ret(0))]))
  end

  def test_diagnostic_carries_the_span_of_the_offending_instruction
    diagnostic = diagnostic_of { M::Verifier.new.verify(diamond([], join_ret: 1)) }
    assert_equal [3, 9], bytes_of(diagnostic.primary_span)
    assert_match(/v1/, diagnostic.message)
  end
end
