# frozen_string_literal: true

require "minitest/autorun" unless defined?(Minitest::Test)
require "block_verifier_helpers"

# Issue #23 受け入れ条件: Verifier対応。MAKE_BLOCK / BLOCK_END / CALL_BLOCK / ARRAY_LEN と関数型 `Fn[...]` の検証。
# 根拠: compiler_blueprint 5節(バイトコードは実行前に検証)、ADR 0004・0011(V002 オペランド、V003 スタック、V008 合流、
# V009 未初期化、V010 引数個数、V011 関数表、V012 型)、ADR 0021(V017 ブロックの領域の不正)。
class BlockFlowM7Test < Minitest::Test
  include BlockVerifierHelpers

  def test_body_must_end_with_exactly_the_result_value
    assert_equal "LUMA-V017", code(good([[:POP], [:POP]]))
    assert_nil code(good([[:POP]])) # 先頭の値が残ればよい(下の引数は STORE_LOCAL 済み)
    assert_equal "LUMA-V017", code(good([[:ADD], [:CONST, 0]]))
    assert_equal "LUMA-V012", code(good([[:EQ]]))
  end

  def test_body_starts_with_the_params_on_the_stack
    underflow = [[:MAKE_BLOCK, [:end, 0]], [:POP], [:POP], [:CONST, 0], [:BLOCK_END, nil, :end], [:CALL, [1, 1]],
                 [:RETURN]]
    assert_equal "LUMA-V003", code(underflow)
    identity = [[:MAKE_BLOCK, [:end, 0]], [:BLOCK_END, nil, :end], [:CALL, [1, 1]], [:RETURN]]
    assert_nil code(identity) # 引数(Int)がそのまま結果の1値になる
  end

  def test_body_reads_locals_as_they_were_when_the_block_was_made
    reads = [[:MAKE_BLOCK, [:end, 0]], [:STORE_LOCAL, 0], [:LOAD_LOCAL, 1], [:BLOCK_END, nil, :end], [:CALL, [1, 1]],
             [:RETURN]]
    assert_equal "LUMA-V009", code(reads)
    assert_nil code([[:CONST, 0], [:STORE_LOCAL, 1]] + reads)
  end

  def test_the_closure_type_comes_from_the_block_type_table
    assert_equal "LUMA-V012", code(good, block_types: [:"Fn[Int,Bool]"]) # BLOCK_ENDの型 / gの引数の型
    assert_equal "LUMA-V012", code(good, block_types: [:"Fn[Bool,Int]"]) # 引数の型が違う(STORE以降の型)
  end

  def test_call_block_checks_slot_argc_and_types
    assert_equal "LUMA-V010", code(good, g: [[:CONST, 0], [:CALL_BLOCK, [0, 0]], [:RETURN]])
    assert_equal "LUMA-V010", code(good, g: [[:CONST, 0], [:CONST, 0], [:CALL_BLOCK, [0, 2]], [:RETURN]])
    assert_equal "LUMA-V002", code(good, g: [[:CONST, 0], [:CALL_BLOCK, [5, 1]], [:RETURN]])
    assert_equal "LUMA-V002", code(good, g: [[:CONST, 0], [:CALL_BLOCK, 0], [:RETURN]])
    assert_equal "LUMA-V002", code(good, g: [[:CONST, 0], [:CALL_BLOCK, [0, -1]], [:RETURN]])
    assert_equal "LUMA-V012", code(good, g: [[:CONST, 1], [:CALL_BLOCK, [0, 1]], [:RETURN]]) # 引数の型
    assert_equal "LUMA-V003", code(good, g: [[:CALL_BLOCK, [0, 1]], [:RETURN]]) # 引数が無い
  end

  def test_call_block_needs_an_initialized_function_typed_local
    not_function = [[:CONST, 0], [:STORE_LOCAL, 1], [:CONST, 0], [:CALL_BLOCK, [1, 1]], [:RETURN]]
    assert_equal "LUMA-V012", code(good, g: not_function, g_locals: 2)
    assert_equal "LUMA-V009", code(good, g: [[:CONST, 0], [:CALL_BLOCK, [1, 1]], [:RETURN]], g_locals: 2)
  end

  def test_function_types_are_only_allowed_as_the_last_parameter_and_never_as_a_return_type
    assert_equal "LUMA-V011", code(good, g_params: [FN, :Int], g_locals: 2)
    assert_equal "LUMA-V011", code(good, g_params: [:"Fn[Nope,Int]"])
    assert_equal "LUMA-V011", code(good, g_params: [:"Fn[Fn[Int,Int],Int]"])
    program = build(good)
    returns_fn = B::Program.new(instructions: program.instructions, constants: program.constants,
                                spans: program.spans, block_types: [FN],
                                functions: [fn(2, ret: FN, locals: 2), program.functions.last])
    assert_equal "LUMA-V011", code_of(returns_fn)
  end

  def test_block_type_table_entries_must_be_flat_known_function_types
    ["Int", "Fn[Fn[Int,Int],Int]", "Fn[Nope,Int]", "Array[Int]", "Fn[]", "Fn[Int"].each do |entry|
      assert_equal "LUMA-V017", code(good, block_types: [FN, entry.to_sym]), entry
    end
    assert_equal "LUMA-V017", code(good, block_types: [FN, 5])
    assert_equal "LUMA-V017", code(good, block_types: {})
  end

  def test_function_types_cannot_be_array_elements_or_compared
    assert_equal "LUMA-V014", code(good, array_types: [:"Array[Fn[Int,Int]]"])
    eq = [[:MAKE_BLOCK, [:end, 0]], [:STORE_LOCAL, 0], [:CONST, 0], [:BLOCK_END, nil, :end], [:STORE_LOCAL, 1],
          [:LOAD_LOCAL, 1], [:LOAD_LOCAL, 1], [:EQ], [:POP], [:CONST, 0], [:RETURN]]
    assert_equal "LUMA-V012", code(eq)
  end

  def test_array_len_pops_an_array_and_pushes_an_int
    base = [[:CONST, 0], [:NEW_ARRAY, [0, 1]]]
    assert_nil code(base + [[:ARRAY_LEN], [:RETURN]], array_types: [:"Array[Int]"])
    assert_equal "LUMA-V012", code(base + [[:ARRAY_LEN], [:ARRAY_LEN], [:RETURN]], array_types: [:"Array[Int]"])
    assert_equal "LUMA-V003", code([[:ARRAY_LEN], [:RETURN]])
    assert_equal "LUMA-V002", code(base + [[:ARRAY_LEN, 1], [:RETURN]], array_types: [:"Array[Int]"])
  end

  def test_code_after_a_block_end_must_not_fall_off_the_function
    assert_equal "LUMA-V005", code([[:MAKE_BLOCK, [:end, 0]], [:STORE_LOCAL, 0], [:LOAD_LOCAL, 0],
                                    [:BLOCK_END, nil, :end]])
  end

  def test_compiler_output_passes_the_verifier
    program = compile(with_blocks("times(2) do |i|\n  tmp = i\nend\n[1].each do |v|\n  tmp = v\nend\n0"))
    assert_nil code_of(program)
  end
end
