# frozen_string_literal: true

require "minitest/autorun" unless defined?(Minitest::Test)
require "block_verifier_helpers"

# Issue #50 受け入れ条件: ブロック本体のSTORE_LOCALで外側ローカルの型を壊す.lbcをVerifierが拒否する。
# 根拠: ADR 0021(ブロックは作ったフレームのローカルを共有する)、ADR 0054(LUMA-V018)。
# 定数: 0 => 1(Int), 1 => true(Bool), 2 => "n"(String)。
class BlockStoreVerifierTest < Minitest::Test
  include BlockVerifierHelpers

  # ADR 0054 (1): 型が決まっているslotへ、本体が型違いを代入する(Issueの再現)
  def test_rejects_a_body_storing_a_different_type_into_an_outer_local
    list = [[:CONST, 0], [:STORE_LOCAL, 1], [:MAKE_BLOCK, [:end, 0]], [:STORE_LOCAL, 0],
            [:CONST, 2], [:STORE_LOCAL, 1], [:LOAD_LOCAL, 0], [:BLOCK_END, nil, :end],
            [:CALL, [1, 1]], [:RETURN]]
    assert_equal "LUMA-V018", code(list)
  end

  # 同じ型の代入は従来どおり通る
  def test_accepts_a_body_storing_the_same_type_into_an_outer_local
    list = [[:CONST, 0], [:STORE_LOCAL, 1], [:MAKE_BLOCK, [:end, 0]], [:STORE_LOCAL, 0],
            [:CONST, 0], [:STORE_LOCAL, 1], [:LOAD_LOCAL, 0], [:BLOCK_END, nil, :end],
            [:CALL, [1, 1]], [:RETURN]]
    assert_nil code(list)
  end

  # 入れ子: 内側の本体から、外側の関数のローカルへ型違いを代入する
  def test_rejects_a_nested_body_storing_a_different_type_into_the_outer_function_local
    list = [[:CONST, 0], [:STORE_LOCAL, 2], [:MAKE_BLOCK, [:outer, 0]], [:STORE_LOCAL, 0],
            [:MAKE_BLOCK, [:inner, 0]], [:STORE_LOCAL, 1], [:CONST, 1], [:STORE_LOCAL, 2],
            [:LOAD_LOCAL, 1], [:BLOCK_END, nil, :inner], [:CALL, [1, 1]], [:BLOCK_END, nil, :outer],
            [:CALL, [1, 1]], [:RETURN]]
    assert_equal "LUMA-V018", code(list, f_locals: 3)
  end

  # 入れ子: 外側の本体が作ったローカル(MAKE_BLOCKの時点で型が決まっている)へ、内側が型違いを代入する
  def test_rejects_a_nested_body_storing_into_a_local_made_by_the_outer_body
    list = [[:MAKE_BLOCK, [:outer, 0]], [:STORE_LOCAL, 0], [:CONST, 0], [:STORE_LOCAL, 2],
            [:MAKE_BLOCK, [:inner, 0]], [:STORE_LOCAL, 1], [:CONST, 2], [:STORE_LOCAL, 2],
            [:LOAD_LOCAL, 1], [:BLOCK_END, nil, :inner], [:CALL, [1, 1]], [:BLOCK_END, nil, :outer],
            [:CALL, [1, 1]], [:RETURN]]
    assert_equal "LUMA-V018", code(list, f_locals: 3)
  end

  # ADR 0054 (2): MAKE_BLOCKの時点で未初期化のslotを本体が書き、後から外側が別の型で初期化する
  def test_rejects_an_outer_store_of_another_type_into_a_slot_the_body_writes
    list = [[:MAKE_BLOCK, [:end, 0]], [:STORE_LOCAL, 0], [:CONST, 0], [:STORE_LOCAL, 1],
            [:LOAD_LOCAL, 0], [:BLOCK_END, nil, :end], [:CALL, [1, 1]], [:POP],
            [:CONST, 2], [:STORE_LOCAL, 1], [:CONST, 0], [:RETURN]]
    assert_equal "LUMA-V018", code(list)
  end

  # 未初期化のslotを本体が書き、外側が同じ型で書くのは許す。本体の引数・新ローカルも許す
  def test_accepts_uninitialized_slots_written_with_one_type
    list = [[:MAKE_BLOCK, [:end, 0]], [:STORE_LOCAL, 0], [:CONST, 0], [:STORE_LOCAL, 1],
            [:LOAD_LOCAL, 0], [:BLOCK_END, nil, :end], [:CALL, [1, 1]], [:POP],
            [:CONST, 0], [:STORE_LOCAL, 1], [:CONST, 0], [:RETURN]]
    assert_nil code(list)
  end
end
