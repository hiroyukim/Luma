# frozen_string_literal: true

require "minitest/autorun" unless defined?(Minitest::Test)
require "lbc_helpers"
require "bytes_builtins_helpers"

# Issue #53 受け入れ条件: .lbc の往復(新しい命令 BYTES_GET・BYTES_SLICE・BYTES_CONCAT・BYTES_FROM_ARRAY・
# STR_FROM_BYTES)。根拠: ADR 0062、ADR 0015(.lbcの互換追加)。
class BytesBuiltinsLbcTest < Minitest::Test
  include BytesBuiltinsHelpers
  include LbcHelpers

  # --- .lbc の往復(ADR 0015) ---
  LBC_SOURCE = BytesBuiltinsPrograms::LBC_SOURCE

  def test_lbc_round_trips_the_new_instructions_and_runs
    program, src, text = lbc_of(LBC_SOURCE)
    ops = program.instructions.map(&:opcode)
    %i[BYTES_GET BYTES_SLICE BYTES_CONCAT BYTES_FROM_ARRAY STR_FROM_BYTES].each { |op| assert_includes ops, op }
    assert_equal 1, JSON.parse(text)["format_version"]
    loaded, = Luma::Bytecode::Serializer.load(text)
    assert same_program?(program, loaded)
    assert_equal 2004 + 97, Luma::VM.new.run(loaded).value
    assert_equal Luma::Bytecode::Serializer.dump(loaded, source: src), text
  end

  def test_lbc_with_a_bad_operand_is_rejected_by_the_verifier
    doc = JSON.parse(lbc_of(LBC_SOURCE)[2])
    doc["instructions"].each { |i| i["operand"] = 99 if i["op"] == "STR_FROM_BYTES" }
    assert_equal "LUMA-V002", load_error(JSON.generate(doc)).code
    doc = JSON.parse(lbc_of(LBC_SOURCE)[2])
    doc["instructions"].each { |i| i["operand"] = 0 if i["op"] == "BYTES_GET" }
    assert_equal "LUMA-V002", load_error(JSON.generate(doc)).code
  end

  def test_lbc_with_an_unknown_new_looking_opcode_is_still_rejected
    doc = JSON.parse(lbc_of(LBC_SOURCE)[2])
    doc["instructions"].each { |i| i["op"] = "BYTES_SET" if i["op"] == "BYTES_GET" }
    assert_equal "LUMA-V001", load_error(JSON.generate(doc)).code
  end

  def test_old_lbc_without_the_new_instructions_still_loads
    _program, _src, text = lbc_of("def main: Int\n  byte_length(to_bytes(\"ab\"))\nend\n")
    loaded, = Luma::Bytecode::Serializer.load(text)
    assert_equal 2, Luma::VM.new.run(loaded).value
  end

  def test_disassembly_lists_the_new_opcodes
    program, src, = lbc_of(LBC_SOURCE)
    listing = Luma::Bytecode::Disassembler.new.disassemble(program, source: src)
    %w[BYTES_GET BYTES_SLICE BYTES_CONCAT BYTES_FROM_ARRAY STR_FROM_BYTES].each { |op| assert_includes listing, op }
  end
end
