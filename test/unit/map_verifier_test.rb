# frozen_string_literal: true

require "minitest/autorun" unless defined?(Minitest::Test)
require "tmpdir"
require "array_helpers"
require "lbc_helpers"
require "map_programs"
require "verifier_helpers"
require "map_value_programs"

# Issue #52 受け入れ条件: Verifier・.lbc の往復(新しい命令 NEW_MAP・MAP_SET・MAP_GET・MAP_HAS・MAP_REMOVE・MAP_LEN・
# MAP_KEYS と Map型表)。根拠: ADR 0061、ADR 0015(.lbcの互換追加)、ADR 0017(Verifierの規則 V002/V003/V012/V014)。
class MapVerifierTest < Minitest::Test
  include ArrayHelpers
  include LbcHelpers
  include VerifierM4Helpers

  MII = :"Map[Int,Int]"
  MSI = :"Map[String,Int]"
  OPT = [["Option[Int]", [["Some", [:Int]], ["None", []]]]].freeze

  def map_program(body, ret: :Int, maps: [MII], enums: OPT, constants: [1, true, "s"])
    enum_types = enums.map { |name, variants| Luma::Bytecode::EnumType.new(name: name, variants: variants) }
    prog = program(body + [ins(:RETURN)], constants: constants, functions: [fn(2, ret: ret)])
    Luma::Bytecode::Program.new(**prog.to_h, map_types: maps, enums: enum_types, array_types: [:"Array[Int]"])
  end

  def code(body, **) = code_of(map_program(body, **))

  def new_map = [ins(:NEW_MAP, 0)]
  def int = ins(:CONST, 0)

  # --- 命令の形(オペランド) ---
  def test_the_compiler_emits_the_new_opcodes
    body = "m = Map[Int, Int]()\nm.set(1, 2)\nm.remove(1)\nm.has(1)\nm.keys()\nm.len() + get_or(m, 1, 0)\n"
    ops = opcodes(MapPrograms.source(body))
    %i[NEW_MAP MAP_SET MAP_REMOVE MAP_HAS MAP_KEYS MAP_LEN MAP_GET].each { |op| assert_includes ops, op }
  end

  def test_accepts_len_has_and_remove_on_a_matching_map
    assert_nil code(new_map + [ins(:MAP_LEN)])
    assert_nil code(new_map + [int, ins(:MAP_HAS)], ret: :Bool)
    assert_nil code(new_map + [int, ins(:MAP_REMOVE)], ret: :Bool)
  end

  def test_accepts_set_get_and_keys_on_a_matching_map
    assert_nil code(new_map + [int, int, ins(:MAP_SET)], ret: :Unit)
    assert_nil code(new_map + [int, ins(:MAP_GET, 0)], ret: :"Option[Int]")
    assert_nil code(new_map + [ins(:MAP_KEYS)], ret: :"Array[Int]")
  end

  def test_new_map_operand_must_index_the_map_type_table
    assert_equal "LUMA-V002", code([ins(:NEW_MAP, 1), ins(:MAP_LEN)])
    assert_equal "LUMA-V002", code([ins(:NEW_MAP, -1), ins(:MAP_LEN)])
    assert_equal "LUMA-V002", code([ins(:NEW_MAP), ins(:MAP_LEN)])
    assert_equal "LUMA-V002", code([ins(:NEW_MAP, [0, 0]), ins(:MAP_LEN)])
  end

  def test_operandless_opcodes_reject_an_operand
    %i[MAP_SET MAP_HAS MAP_REMOVE MAP_LEN MAP_KEYS].each do |op|
      assert_equal "LUMA-V002", code(new_map + [int, int, ins(op, 0)], ret: :Unit), op.to_s
    end
  end

  def test_map_get_operand_must_be_in_the_enum_table
    assert_equal "LUMA-V002", code(new_map + [int, ins(:MAP_GET, 5)], ret: :"Option[Int]")
    assert_equal "LUMA-V002", code(new_map + [int, ins(:MAP_GET)], ret: :"Option[Int]")
    assert_equal "LUMA-V002", code(new_map + [int, ins(:MAP_GET, [0, 0])], ret: :"Option[Int]")
  end

  def test_map_get_enum_must_be_option_of_the_value_type
    other = [["Option[String]", [["Some", [:String]], ["None", []]]]]
    assert_equal "LUMA-V002", code(new_map + [int, ins(:MAP_GET, 0)], enums: other, ret: :"Option[String]")
    shaped = [["Option[Int]", [["None", []], ["Some", [:Int]]]]]
    assert_equal "LUMA-V002", code(new_map + [int, ins(:MAP_GET, 0)], enums: shaped, ret: :"Option[Int]")
    plain = [["Pair", [["A", [:Int]], ["B", []]]]]
    assert_equal "LUMA-V002", code(new_map + [int, ins(:MAP_GET, 0)], enums: plain, ret: :Pair)
  end

  # --- 型 ---
  def test_set_key_and_value_types_must_match_the_map
    assert_equal "LUMA-V012", code(new_map + [ins(:CONST, 2), int, ins(:MAP_SET)], ret: :Unit) # キーが String
    assert_equal "LUMA-V012", code(new_map + [int, ins(:CONST, 1), ins(:MAP_SET)], ret: :Unit) # 値が Bool
  end

  def test_lookup_key_type_must_match_the_map
    assert_equal "LUMA-V012", code(new_map + [ins(:CONST, 1), ins(:MAP_HAS)], ret: :Bool)
    assert_equal "LUMA-V012", code(new_map + [ins(:CONST, 2), ins(:MAP_REMOVE)], ret: :Bool)
    assert_equal "LUMA-V012", code(new_map + [ins(:CONST, 2), ins(:MAP_GET, 0)], ret: :"Option[Int]")
  end

  def test_operations_on_a_non_map_are_v012
    assert_equal "LUMA-V012", code([int, ins(:MAP_LEN)])
    assert_equal "LUMA-V012", code([int, ins(:MAP_KEYS)], ret: :"Array[Int]")
    assert_equal "LUMA-V012", code([int, int, ins(:MAP_HAS)], ret: :Bool)
    assert_equal "LUMA-V012", code([int, int, int, ins(:MAP_SET)], ret: :Unit)
  end

  def test_an_array_is_not_a_map
    assert_equal "LUMA-V012", code([int, int, ins(:NEW_ARRAY, [0, 2]), ins(:MAP_LEN)])
  end

  def test_array_operations_on_a_map_are_v012
    assert_equal "LUMA-V012", code(new_map + [ins(:ARRAY_LEN)])
  end

  def test_result_types
    assert_equal "LUMA-V012", code(new_map + [ins(:MAP_LEN)], ret: :Bool)
    assert_equal "LUMA-V012", code(new_map + [ins(:MAP_KEYS)], ret: :"Array[String]")
    assert_equal "LUMA-V012", code(new_map + [int, ins(:MAP_HAS)], ret: :Int)
    assert_equal "LUMA-V012", code(new_map + [int, int, ins(:MAP_SET)], ret: :Int)
  end

  def test_stack_underflow_is_v003
    assert_equal "LUMA-V003", code([ins(:MAP_LEN)])
    assert_equal "LUMA-V003", code([ins(:MAP_KEYS)], ret: :"Array[Int]")
    assert_equal "LUMA-V003", code(new_map + [ins(:MAP_HAS)], ret: :Bool)
    assert_equal "LUMA-V003", code(new_map + [int, ins(:MAP_SET)], ret: :Unit)
    assert_equal "LUMA-V003", code([ins(:MAP_GET, 0)], ret: :"Option[Int]")
  end

  def test_maps_cannot_be_compared
    assert_equal "LUMA-V012", code(new_map + new_map + [ins(:EQ)], ret: :Bool)
    assert_equal "LUMA-V012", code(new_map + new_map + [ins(:NE)], ret: :Bool)
  end
end
