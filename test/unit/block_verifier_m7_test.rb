# frozen_string_literal: true

require "minitest/autorun" unless defined?(Minitest::Test)
require "block_verifier_helpers"

# Issue #23 受け入れ条件: Verifier対応。MAKE_BLOCK / BLOCK_END / CALL_BLOCK / ARRAY_LEN と関数型 `Fn[...]` の検証。
# 根拠: compiler_blueprint 5節(バイトコードは実行前に検証)、ADR 0004・0011(V002 オペランド、V003 スタック、V008 合流、
# V009 未初期化、V010 引数個数、V011 関数表、V012 型)、ADR 0021(V017 ブロックの領域の不正)。
class BlockVerifierM7Test < Minitest::Test
  include BlockVerifierHelpers

  def test_accepts_a_well_formed_block_call
    assert_nil code(good)
  end

  def test_accepts_nested_blocks
    list = [[:MAKE_BLOCK, [:outer, 0]], [:STORE_LOCAL, 0],
            [:MAKE_BLOCK, [:inner, 0]], [:STORE_LOCAL, 1], [:LOAD_LOCAL, 1], [:BLOCK_END, nil, :inner],
            [:CALL, [1, 1]], [:BLOCK_END, nil, :outer], [:CALL, [1, 1]], [:RETURN]]
    assert_nil code(list)
  end

  def test_accepts_a_body_with_its_own_branches_and_a_block_in_a_loop
    list = [[:MAKE_BLOCK, [:end, 0]], [:STORE_LOCAL, 0], [:CONST, 1], %i[JUMP_IF_FALSE else], [:LOAD_LOCAL, 0],
            %i[JUMP end], [:CONST, 0, :else], [:BLOCK_END, nil, :end], [:CALL, [1, 1]], [:RETURN]]
    assert_nil code(list)
    loop_list = [[:CONST, 1, :top], %i[JUMP_IF_FALSE out], [:MAKE_BLOCK, [:end, 0]], [:STORE_LOCAL, 0],
                 [:LOAD_LOCAL, 0], [:BLOCK_END, nil, :end], [:CALL, [1, 1]], [:POP], %i[JUMP top],
                 [:CONST, 0, :out], [:RETURN]]
    assert_nil code(loop_list, f_locals: 1)
  end

  def test_make_block_operand_must_be_a_later_block_end_and_a_known_type
    [[[6, 0]], [[7, 5]], [[2, 0]], [7], [nil], [[99, 0]], [[0, 0]]].each do |(operand)|
      list = good
      list[0] = [:MAKE_BLOCK, operand]
      assert_equal "LUMA-V002", code(list), operand.inspect
    end
  end

  def test_block_end_without_make_block_is_v017
    assert_equal "LUMA-V017", code([[:CONST, 0], [:BLOCK_END], [:RETURN]])
  end

  def test_two_make_blocks_cannot_share_a_block_end
    list = [[:MAKE_BLOCK, [:end, 0]], [:STORE_LOCAL, 0], [:MAKE_BLOCK, [:end, 0]], [:LOAD_LOCAL, 0],
            [:BLOCK_END, nil, :end], [:CALL, [1, 1]], [:RETURN]]
    assert_equal "LUMA-V017", code(list)
  end

  def test_overlapping_bodies_are_v017
    list = [[:MAKE_BLOCK, [:a, 0]], [:MAKE_BLOCK, [:b, 0]], [:CONST, 0], [:BLOCK_END, nil, :a], [:CONST, 0],
            [:BLOCK_END, nil, :b], [:CALL, [1, 1]], [:RETURN]]
    assert_equal "LUMA-V017", code(list)
  end

  def test_return_and_defer_inside_a_body_are_v017
    [[:RETURN], [:RETURN_UNWIND]].each do |inner|
      list = [[:MAKE_BLOCK, [:end, 0]], [:STORE_LOCAL, 0], inner, [:LOAD_LOCAL, 0], [:BLOCK_END, nil, :end],
              [:CALL, [1, 1]], [:RETURN]]
      assert_equal "LUMA-V017", code(list), inner.inspect
    end
    deferred = [[:MAKE_BLOCK, [:end, 0]], [:STORE_LOCAL, 0], %i[DEFER defer_end], [:DEFER_END, nil, :defer_end],
                [:LOAD_LOCAL, 0], [:BLOCK_END, nil, :end], [:CALL, [1, 1]], [:RETURN]]
    assert_equal "LUMA-V017", code(deferred)
  end

  def test_a_block_inside_a_defer_body_is_accepted
    list = [%i[DEFER defer_end], [:MAKE_BLOCK, [:end, 0]], [:STORE_LOCAL, 0], [:LOAD_LOCAL, 0],
            [:BLOCK_END, nil, :end], [:CALL, [1, 1]], [:POP], [:DEFER_END, nil, :defer_end], [:CONST, 0], [:RETURN]]
    assert_nil code(list)
  end

  def test_branches_may_not_cross_a_body_boundary
    into = [[:CONST, 1], %i[JUMP_IF_FALSE inside], [:MAKE_BLOCK, [:end, 0]], [:STORE_LOCAL, 0],
            [:LOAD_LOCAL, 0, :inside], [:BLOCK_END, nil, :end], [:CALL, [1, 1]], [:RETURN]]
    assert_equal "LUMA-V017", code(into, f_locals: 1)
    out = [[:MAKE_BLOCK, [:end, 0]], [:STORE_LOCAL, 0], [:CONST, 1], %i[JUMP_IF_FALSE after], [:LOAD_LOCAL, 0],
           [:BLOCK_END, nil, :end], [:CALL, [1, 1], :after], [:RETURN]]
    assert_equal "LUMA-V017", code(out, f_locals: 1)
  end
end
