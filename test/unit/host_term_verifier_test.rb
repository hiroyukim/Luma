# frozen_string_literal: true

require "minitest/autorun" unless defined?(Minitest::Test)
require "tmpdir"
require "host_fd_helpers"
require "host_term_helpers"
require "lbc_helpers"
require "verifier_helpers"
require "test_helper"

# Issue #102 受け入れ条件: 命令 `TERM_RAW`・`TERM_SIZE`・`POLL` の Verifier(型検査・効果検査)と .lbc の往復
# (`format_version` は 1 のまま。ADR 0066 の `FD_*` と同じ互換追加)。MIR 経路は対象外(H001)。
# 根拠: ADR 0107「GC・Verifier・形式への影響」、ADR 0066 決定9、ADR 0017(V002/V003/V012)、ADR 0113。
class HostTermVerifierTest < Minitest::Test
  include HostFdHelpers
  include LbcHelpers
  include VerifierM4Helpers
  include LumaTestHelper

  NEW_OPCODES = %i[TERM_RAW TERM_SIZE POLL].freeze
  SOURCE = "def main: Int\n  host_term_raw(0, 0) + host_term_size(0) + host_poll(0, 0)\nend\n"

  def build(body, ret: :Int)
    prog = program(body.flatten + [ins(:RETURN)], constants: [1, true, "s"], functions: [fn(2, ret: ret)])
    Luma::Bytecode::Program.new(**prog.to_h, array_types: [:"Array[Int]"])
  end

  def code(body, **) = code_of(build(body, **))

  def int = ins(:CONST, 0)
  def bool = ins(:CONST, 1)
  def str = ins(:CONST, 2)

  def test_the_compiler_emits_the_new_opcodes_without_operands
    program = Luma::Compiler.new.compile(Luma::TypeChecker.new.check(parse(SOURCE)))
    found = program.instructions.select { |i| NEW_OPCODES.include?(i.opcode) }
    assert_equal NEW_OPCODES.sort, found.map(&:opcode).sort
    found.each { |i| assert_nil i.operand }
  end

  def test_lbc_round_trips_the_new_instructions_and_runs_with_the_same_value
    program, src, text = lbc_of(SOURCE)
    assert_equal 1, JSON.parse(text)["format_version"]
    loaded, = Luma::Bytecode::Serializer.load(text)
    assert same_program?(program, loaded)
    assert_equal Luma::Bytecode::Serializer.dump(loaded, source: src), text
    tty = HostTermHelpers::FakeTty.new(size: [2, 3], readable: true)
    fds = Luma::Host::Fds.new(stdin: tty, stdout: StringIO.new, stderr: StringIO.new)
    assert_equal 0 + ((2 * 65_536) + 3) + 1, Luma::VM.new(fds: fds).run(loaded).value
  end

  def test_disassembly_lists_the_new_opcodes
    program, src, = lbc_of(SOURCE)
    listing = Luma::Bytecode::Disassembler.new.disassemble(program, source: src)
    NEW_OPCODES.each { |op| assert_includes listing, op.to_s }
  end

  def test_accepts_each_instruction_with_the_right_operand_types
    [[int, int, ins(:TERM_RAW)], [int, ins(:TERM_SIZE)], [int, int, ins(:POLL)]].each do |body|
      assert_nil code(body), body.map(&:opcode).inspect
    end
  end

  def test_result_types_are_checked
    assert_equal "LUMA-V012", code([int, int, ins(:TERM_RAW), ins(:STR_BYTESIZE)])
    assert_equal "LUMA-V012", code([int, ins(:TERM_SIZE), ins(:STR_BYTESIZE)])
    assert_equal "LUMA-V012", code([int, int, ins(:POLL), ins(:STR_BYTESIZE)])
    assert_equal "LUMA-V012", code([int, int, ins(:POLL)], ret: :Bool)
  end

  def test_operand_types_are_checked
    [[str, int, ins(:TERM_RAW)], [int, bool, ins(:TERM_RAW)], [str, ins(:TERM_SIZE)], [bool, ins(:TERM_SIZE)],
     [str, int, ins(:POLL)], [int, bool, ins(:POLL)]].each do |body|
      assert_equal "LUMA-V012", code(body), body.map(&:opcode).inspect
    end
  end

  def test_stack_underflow_is_v003
    assert_equal "LUMA-V003", code([int, ins(:TERM_RAW)])
    assert_equal "LUMA-V003", code([ins(:TERM_RAW)])
    assert_equal "LUMA-V003", code([ins(:TERM_SIZE)])
    assert_equal "LUMA-V003", code([int, ins(:POLL)])
  end

  def test_instructions_take_no_operand
    assert_equal "LUMA-V002", code([int, int, ins(:TERM_RAW, 0)])
    assert_equal "LUMA-V002", code([int, ins(:TERM_SIZE, 0)])
    assert_equal "LUMA-V002", code([int, int, ins(:POLL, 1)])
  end

  # MIR 経路は対象外(ADR 0066・0107): host_* を使うプログラムは LUMA-H001 のまま。
  def test_ir_command_rejects_the_new_builtins_with_h001
    Dir.mktmpdir("luma-term") do |dir|
      path = File.join(dir, "p.lm")
      File.write(path, SOURCE)
      _out, err, status = run_luma("ir", path)
      assert_equal 2, status
      assert_includes err, "LUMA-H001"
    end
  end
end
