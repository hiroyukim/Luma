# frozen_string_literal: true

require "minitest/autorun" unless defined?(Minitest::Test)
require "tmpdir"
require "host_fd_helpers"
require "lbc_helpers"
require "verifier_helpers"

# Issue #69 受け入れ条件: Verifier・.lbc・MIR 対象外・CLI(別プロセス、--disable-gems)。
# 根拠: ADR 0073 決定1、ADR 0015(.lbc の互換追加)、ADR 0017(Verifier の規則)。
class HostExitLbcCliTest < Minitest::Test
  include HostFdHelpers
  include LbcHelpers
  include VerifierM4Helpers

  ERR_MAIN = "require \"std/error\"\n\ndef main: Result[Unit, Error]\n  " \
             "Err(Error.new(kind: Failed, message: \"boom\"))\nend\n"

  def exiting(code, extra = "")
    "def main: Int\n  #{extra}\n  host_exit(#{code})\n  7\nend\n"
  end

  # --- main の戻り値の規則は変えない ---
  def test_main_result_rules_are_unchanged
    err = ERR_MAIN
    Dir.mktmpdir do |dir|
      src = File.join(dir, "e.lm")
      File.write(src, err)
      assert_equal ["", "error: boom\n", 1], run_luma("run", src)
    end
  end

  # --- Verifier・.lbc(新しい命令 HOST_EXIT。format_version は 1 のまま) ---
  def build(body, ret: :Int)
    prog = program(body.flatten + [ins(:RETURN)], constants: [1, true, "s"], functions: [fn(2, ret: ret)])
    Luma::Bytecode::Program.new(**prog.to_h, array_types: [:"Array[Int]"])
  end

  def code(body, **) = code_of(build(body, **))

  def test_the_compiler_emits_host_exit_and_lbc_round_trips
    program, src, text = lbc_of(exiting(2))
    assert_includes program.instructions.map(&:opcode), :HOST_EXIT
    assert_equal 1, JSON.parse(text)["format_version"]
    loaded, = Luma::Bytecode::Serializer.load(text)
    assert same_program?(program, loaded)
    assert_equal Luma::Bytecode::Serializer.dump(loaded, source: src), text
    assert_equal 2, Luma::VM.new.run(loaded).exit_code
    assert_includes Luma::Bytecode::Disassembler.new.disassemble(program, source: src), "HOST_EXIT"
  end

  def test_verifier_accepts_the_right_operand_and_gives_unit
    assert_nil code([ins(:CONST, 0), ins(:HOST_EXIT), ins(:POP), ins(:CONST, 0)])
  end

  def test_verifier_checks_operand_type_result_type_depth_and_operand
    assert_equal "LUMA-V012", code([ins(:CONST, 1), ins(:HOST_EXIT), ins(:POP), ins(:CONST, 0)]) # Bool
    assert_equal "LUMA-V012", code([ins(:CONST, 0), ins(:HOST_EXIT)]) # 結果は Unit で、main は Int
    assert_equal "LUMA-V003", code([ins(:HOST_EXIT), ins(:POP), ins(:CONST, 0)])
    assert_equal "LUMA-V002", code([ins(:CONST, 0), ins(:HOST_EXIT, 0), ins(:POP), ins(:CONST, 0)])
  end

  def test_old_lbc_still_loads
    _program, _src, text = lbc_of("def main: Int\n  1\nend\n")
    loaded, = Luma::Bytecode::Serializer.load(text)
    assert_equal 1, Luma::VM.new.run(loaded).value
  end

  # --- MIR 経路は対象外(H001) ---
  def test_mir_path_is_rejected_with_h001
    Dir.mktmpdir do |dir|
      src = File.join(dir, "x.lm")
      File.write(src, exiting(1))
      _out, err, status = run_luma("ir", src)
      assert_equal 2, status
      assert_includes err, "LUMA-H001"
    end
  end

  # --- CLI(別プロセス、--disable-gems): 終了コード、標準出力、build と exec、--gc-stress ---
  def test_cli_exit_codes_for_run_exec_and_gc_stress
    Dir.mktmpdir do |dir|
      src = File.join(dir, "p.lm")
      lbc = File.join(dir, "p.lbc")
      [0, 1, 2, 255].each do |code|
        File.write(src, exiting(code, "host_write(1, to_bytes(\"hi\"))"))
        expected = ["hi", "", code]
        assert_equal expected, run_luma("run", src)
        assert_equal expected, run_luma("run", "--gc-stress", src)
        assert_equal ["", "", 0], run_luma("build", src, "-o", lbc)
        assert_equal expected, run_luma("exec", lbc)
        assert_equal expected, run_luma("exec", "--gc-stress", lbc)
      end
    end
  end

  def test_cli_out_of_range_is_a_trap_with_exit_one
    Dir.mktmpdir do |dir|
      src = File.join(dir, "p.lm")
      File.write(src, exiting(256))
      out, err, status = run_luma("run", src)
      assert_equal ["", 1], [out, status]
      assert_includes err, "LUMA-R008"
    end
  end

  def test_cli_exit_does_not_print_a_main_value_or_error_line
    Dir.mktmpdir do |dir|
      src = File.join(dir, "p.lm")
      File.write(src, "require \"std/error\"\n\ndef main: Result[Unit, Error]\n  host_exit(2)\n  Ok(())\nend\n")
      assert_equal ["", "", 2], run_luma("run", src)
    end
  end
end
