# frozen_string_literal: true

require "minitest/autorun" unless defined?(Minitest::Test)
require "host_fd_helpers"
require "host_fd_programs"
require "lbc_helpers"
require "verifier_helpers"

# Issue #58 受け入れ条件: Verifier・.lbc の往復(新しい命令7つ。format_version は 1 のまま)。
# 根拠: ADR 0066 決定2、ADR 0015(.lbcの互換追加)、ADR 0017(Verifierの規則 V002/V003/V012)。
class HostFdVerifierTest < Minitest::Test
  include HostFdHelpers
  include LbcHelpers
  include VerifierM4Helpers

  NEW_OPCODES = %i[FD_OPEN FD_READ FD_WRITE FD_CLOSE HOST_ARGS HOST_TAKE_ERROR HOST_TAKE_BYTES].freeze

  def build(body, ret: :Int)
    prog = program(body.flatten + [ins(:RETURN)], constants: [1, true, "s"], functions: [fn(2, ret: ret)])
    Luma::Bytecode::Program.new(**prog.to_h, array_types: [:"Array[Int]"])
  end

  def code(body, **) = code_of(build(body, **))

  def int = ins(:CONST, 0)
  def bool = ins(:CONST, 1)
  def str = ins(:CONST, 2)
  def bytes = [str, ins(:STR_TO_BYTES)]

  def test_the_compiler_emits_the_new_opcodes
    ops = opcodes(HostFdPrograms::ALL_BUILTINS)
    NEW_OPCODES.each { |op| assert_includes ops, op }
  end

  def test_lbc_round_trips_the_new_instructions_and_runs_with_the_same_value
    program, src, text = lbc_of(HostFdPrograms::ALL_BUILTINS)
    assert_equal 1, JSON.parse(text)["format_version"]
    loaded, = Luma::Bytecode::Serializer.load(text)
    assert same_program?(program, loaded)
    assert_equal Luma::Bytecode::Serializer.dump(loaded, source: src), text
    fds, = new_fds
    assert_equal 6_070_754, Luma::VM.new(fds: fds).run(loaded).value
  end

  def test_disassembly_lists_the_new_opcodes
    program, src, = lbc_of(HostFdPrograms::ALL_BUILTINS)
    listing = Luma::Bytecode::Disassembler.new.disassemble(program, source: src)
    NEW_OPCODES.each { |op| assert_includes listing, op.to_s }
  end

  def test_old_lbc_without_the_new_instructions_still_loads
    _program, _src, text = lbc_of("def main: Int\n  byte_length(to_bytes(\"ab\"))\nend\n")
    loaded, = Luma::Bytecode::Serializer.load(text)
    assert_equal 2, Luma::VM.new.run(loaded).value
  end

  # --- 正しい列は通る ---
  def valid_bodies
    [[str, int, ins(:FD_OPEN)], [int, int, ins(:FD_READ)], [int] + bytes + [ins(:FD_WRITE)], [int, ins(:FD_CLOSE)],
     [ins(:HOST_ARGS), ins(:ARRAY_LEN)], [ins(:HOST_TAKE_ERROR), ins(:STR_BYTESIZE)],
     [ins(:HOST_TAKE_BYTES), ins(:BYTES_SIZE)]]
  end

  def test_accepts_each_instruction_with_the_right_operand_types
    valid_bodies.each { |body| assert_nil code(body), body.flatten.map(&:opcode).inspect }
  end

  def test_result_types_are_checked
    assert_equal "LUMA-V012", code([ins(:HOST_ARGS)]) # main は Int を返す
    assert_equal "LUMA-V012", code([ins(:HOST_TAKE_ERROR)])
    assert_equal "LUMA-V012", code([ins(:HOST_TAKE_BYTES)])
    assert_equal "LUMA-V012", code([ins(:HOST_TAKE_BYTES), ins(:STR_BYTESIZE)])
    assert_equal "LUMA-V012", code([int, ins(:FD_CLOSE), ins(:STR_BYTESIZE)])
  end

  def test_operand_types_are_checked
    [[int, int, ins(:FD_OPEN)], [str, bool, ins(:FD_OPEN)], # path は String、mode は Int
     [str, int, ins(:FD_READ)], [int, bool, ins(:FD_READ)],
     [int, str, ins(:FD_WRITE)], [bool, ins(:FD_CLOSE)]].each do |body|
      assert_equal "LUMA-V012", code(body) # bytes は Bytes
    end
  end

  def test_stack_underflow_is_v003
    assert_equal "LUMA-V003", code([int, ins(:FD_OPEN)])
    assert_equal "LUMA-V003", code([ins(:FD_READ)])
    assert_equal "LUMA-V003", code([int, ins(:FD_WRITE)])
    assert_equal "LUMA-V003", code([ins(:FD_CLOSE)])
  end

  def test_instructions_take_no_operand
    assert_equal "LUMA-V002", code([int, ins(:FD_CLOSE, 0)])
    assert_equal "LUMA-V002", code([ins(:HOST_ARGS, 1), ins(:ARRAY_LEN)])
  end

  def test_lbc_with_a_changed_opcode_is_rejected_by_the_verifier
    doc = JSON.parse(lbc_of(HostFdPrograms::ALL_BUILTINS)[2])
    doc["instructions"].each { |i| i["op"] = "FD_SEEK" if i["op"] == "FD_CLOSE" }
    assert_equal "LUMA-V001", load_error(JSON.generate(doc)).code
  end
end
