# frozen_string_literal: true

require "minitest/autorun" unless defined?(Minitest::Test)
require "tmpdir"
require "map_helpers"
require "lbc_helpers"
require "verifier_helpers"
require "map_value_programs"

# Issue #52 受け入れ条件: Map型表(V014)と .lbc の往復。根拠: ADR 0061、ADR 0015(.lbcの互換追加)、ADR 0017。
class MapLbcTest < Minitest::Test
  include MapHelpers
  include LbcHelpers
  include VerifierM4Helpers

  MII = :"Map[Int,Int]"
  MSI = :"Map[String,Int]"

  def map_program(body, maps: [MII])
    prog = program(body + [ins(:RETURN)], constants: [1, true, "s"], functions: [fn(2)])
    Luma::Bytecode::Program.new(**prog.to_h, map_types: maps)
  end

  def code(body, **) = code_of(map_program(body, **))

  def new_map = [ins(:NEW_MAP, 0)]

  # --- Map型表(V014) ---
  def len_code(maps) = code(new_map + [ins(:MAP_LEN)], maps: maps)

  def test_map_type_table_accepts_string_keys
    assert_nil len_code([MSI]) # 型が違っても表の項目としては正しい(NEW_MAP が積む型が決まる)
  end

  def test_map_type_table_rejects_non_map_entries
    assert_equal "LUMA-V014", len_code([:"Array[Int]"])
    assert_equal "LUMA-V014", len_code([:Int])
    assert_equal "LUMA-V014", len_code(:not_a_list)
  end

  def test_map_type_table_rejects_disallowed_keys_and_unknown_values
    assert_equal "LUMA-V014", len_code([:"Map[Bytes,Int]"])
    assert_equal "LUMA-V014", len_code([:"Map[Array[Int],Int]"])
    assert_equal "LUMA-V014", len_code([:"Map[Map[Int,Int],Int]"])
    assert_equal "LUMA-V014", len_code([:"Map[Int,Nope]"])
  end

  def test_map_type_table_rejects_wrong_argument_counts
    assert_equal "LUMA-V014", len_code([:"Map[Int]"])
    assert_equal "LUMA-V014", len_code([:"Map[Int,Int,Int]"])
  end

  def test_map_value_may_be_a_known_nested_type
    assert_nil code(new_map + [ins(:MAP_LEN)], maps: [:"Map[Int,Map[String,Array[Int]]]"])
  end

  def test_map_type_is_a_known_type_in_other_tables
    struct = Luma::Bytecode::StructType.new(name: "Box", fields: [["m", MII]])
    prog = map_program(new_map + [ins(:MAP_LEN)])
    ok = Luma::Bytecode::Program.new(**prog.to_h, structs: [struct])
    assert_nil code_of(ok)
    bad = Luma::Bytecode::StructType.new(name: "Box", fields: [["m", :"Map[Bytes,Int]"]])
    assert_equal "LUMA-V013", code_of(Luma::Bytecode::Program.new(**prog.to_h, structs: [bad]))
  end

  def test_unknown_opcode_names_are_still_rejected
    assert_equal "LUMA-V001", code(new_map + [ins(:MAP_VALUES)])
  end

  # --- .lbc の往復(ADR 0015) ---
  LBC_SOURCE = MapPrograms.source(MapValuePrograms::VALUES["remove then reinsert goes to the end"].first)

  def test_lbc_round_trips_the_map_instructions_and_runs
    program, src, text = lbc_of(LBC_SOURCE)
    ops = program.instructions.map(&:opcode)
    %i[NEW_MAP MAP_SET MAP_REMOVE MAP_KEYS MAP_GET].each { |op| assert_includes ops, op }
    assert_equal [:"Map[Int,Int]"], program.map_types
    assert_equal %w[Map[Int,Int]], JSON.parse(text)["map_types"]
    loaded, = Luma::Bytecode::Serializer.load(text)
    assert same_program?(program, loaded)
    assert_equal 2315, Luma::VM.new.run(loaded).value
    assert_equal Luma::Bytecode::Serializer.dump(loaded, source: src), text
  end

  def test_lbc_without_map_types_still_loads_for_programs_without_maps
    _program, _src, text = lbc_of("def main: Int\n  1 + 2\nend\n")
    doc = JSON.parse(text)
    doc.delete("map_types")
    loaded, = Luma::Bytecode::Serializer.load(JSON.generate(doc))
    assert_equal [], loaded.map_types
    assert_equal 3, Luma::VM.new.run(loaded).value
  end

  def test_lbc_with_a_map_but_no_table_is_rejected_by_the_verifier
    doc = JSON.parse(lbc_of(LBC_SOURCE)[2])
    doc.delete("map_types")
    assert_equal "LUMA-V002", load_error(JSON.generate(doc)).code
  end

  def test_lbc_with_bad_operands_is_rejected_by_the_verifier
    doc = JSON.parse(lbc_of(LBC_SOURCE)[2])
    doc["instructions"].each { |i| i["operand"] = 99 if i["op"] == "NEW_MAP" }
    assert_equal "LUMA-V002", load_error(JSON.generate(doc)).code
    doc = JSON.parse(lbc_of(LBC_SOURCE)[2])
    doc["instructions"].each { |i| i["operand"] = 99 if i["op"] == "MAP_GET" }
    assert_equal "LUMA-V002", load_error(JSON.generate(doc)).code
  end

  def test_lbc_with_a_bad_map_type_table_is_rejected
    doc = JSON.parse(lbc_of(LBC_SOURCE)[2])
    doc["map_types"] = ["Map[Bytes,Int]"]
    assert_equal "LUMA-V014", load_error(JSON.generate(doc)).code
    doc["map_types"] = [1]
    assert_match(/\ALUMA-B/, load_error(JSON.generate(doc)).code)
    doc["map_types"] = "Map[Int,Int]"
    assert_match(/\ALUMA-B/, load_error(JSON.generate(doc)).code)
  end

  def test_disassembly_lists_the_map_type_table_and_opcodes
    program, src, = lbc_of(LBC_SOURCE)
    text = Luma::Bytecode::Disassembler.new.disassemble(program, source: src)
    assert_includes text, "map_type 0: Map[Int,Int]"
    assert_includes text, "NEW_MAP 0"
    assert_includes text, "MAP_KEYS"
  end
end
