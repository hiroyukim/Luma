# frozen_string_literal: true

require "minitest/autorun" unless defined?(Minitest::Test)
require "lbc_helpers"
require "block_helpers"

# Issue #23: .lbc のブロック型表(`block_types`)と新しい命令。根拠: compiler_blueprint 5節末尾(.lbc: format_version必須、
# 読込みは必ずVerifierを通す)、ADR 0015(互換追加)、ADR 0021(format_version は 1 のまま、表はキーが無ければ空)。
class BlockLbcM7Test < Minitest::Test
  include LbcHelpers
  include BlockHelpers

  def document = JSON.parse(lbc_of(PROGRAMS[:blocks])[2])

  def load_doc(doc) = load_error(JSON.generate(doc))

  def test_block_types_are_written_as_function_type_names_and_round_trip
    doc = document
    assert_equal ["Fn[Int,Unit]", "Fn[Int,Int]"], doc["block_types"] # 使われた順、同じ型は1項目
    assert_equal 1, doc["format_version"]
    program, = lbc_of(PROGRAMS[:blocks])
    loaded, = Luma::Bytecode::Serializer.load(JSON.generate(doc))
    assert_equal program.block_types, loaded.block_types
    assert_equal ["Fn[Int,Unit]", "Fn[Int,Int]"], loaded.functions.map { |f| f.params.last.to_s }.grep(/Fn/)
  end

  def test_new_instructions_use_the_existing_operand_shapes
    ops = document["instructions"].select { |i| %w[MAKE_BLOCK CALL_BLOCK].include?(i["op"]) }
    assert(ops.all? { |i| i["operand"].is_a?(Array) && i["operand"].length == 2 })
    assert(document["instructions"].any? { |i| i["op"] == "BLOCK_END" && i["operand"].nil? })
  end

  def test_document_without_block_types_loads_as_an_empty_table
    doc = JSON.parse(lbc_of("1 + 2")[2])
    doc.delete("block_types")
    program, = Luma::Bytecode::Serializer.load(JSON.generate(doc))
    assert_empty program.block_types
  end

  def test_block_types_in_the_wrong_shape_are_b004
    doc = document
    doc["block_types"] = {}
    assert_equal "LUMA-B004", load_doc(doc).code
    doc["block_types"] = [5]
    assert_equal "LUMA-B004", load_doc(doc).code
    doc["block_types"] = ["drop table"]
    assert_equal "LUMA-B004", load_doc(doc).code
  end

  def forged(opcode)
    doc = document
    yield doc, doc["instructions"].index { |ins| ins["op"] == opcode }
    load_doc(doc).code
  end

  def test_forged_block_tables_and_regions_are_rejected_by_the_verifier
    assert_equal "LUMA-V017", forged("MAKE_BLOCK") { |doc, _at| doc["block_types"] = ["Int"] }
    replaced = forged("BLOCK_END") do |doc, at|
      doc["instructions"][at] = { "op" => "RETURN", "operand" => nil, "span" => nil }
    end
    assert_includes %w[LUMA-V002 LUMA-V017], replaced
    wrong_argc = forged("CALL_BLOCK") do |doc, at|
      doc["instructions"][at]["operand"] = [doc["instructions"][at]["operand"][0], 5]
    end
    assert_equal "LUMA-V010", wrong_argc
  end

  def test_loaded_program_runs_like_the_compiled_one
    program, = lbc_of(PROGRAMS[:blocks])
    loaded, = Luma::Bytecode::Serializer.load(lbc_of(PROGRAMS[:blocks])[2])
    assert_equal 146, Luma::VM.new.run(program).value
    assert_equal 146, Luma::VM.new.run(loaded).value
  end
end
