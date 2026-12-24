# frozen_string_literal: true

require "minitest/autorun" unless defined?(Minitest::Test)
require "enum_cli_helpers"
require "generic_programs"

# Issue #16(Option/Result・try)のCLI: 別プロセスで run/build/exec し、stdout・stderr・終了コードを確認する。
# 根拠: compiler_blueprint 3.4・3.6、ADR 0015(.lbc)、ADR 0019。
class GenericCLITest < Minitest::Test
  include EnumCLIHelpers
  include GenericPrograms

  def test_run_prints_the_value_of_a_try_program
    out, err, status = run_text(GenericPrograms::PROGRAMS["try unwraps Ok"].first, "run")
    assert_equal 0, status, err
    assert_equal "5\n", out
    assert_equal "", err
  end

  def test_run_prints_the_value_after_an_early_err_return
    out, err, status = run_text("#{TRY_FNS}#{main_of('value(add(0, 1))')}", "run")
    assert_equal 0, status, err
    assert_equal "-12\n", out
  end

  def test_try_outside_a_result_function_is_reported_with_position
    text = "def main: Int\n  try(Ok(1))\nend\n"
    out, err, status = run_text(text, "run")
    assert_equal 2, status
    assert_equal "", out
    assert_match(/prog\.lm:2:3: error\[LUMA-T019\]/, err)
  end

  def test_untyped_none_is_reported_with_position
    out, err, status = run_text("def main: Int\n  x = None\n  0\nend\n", "run")
    assert_equal 2, status
    assert_equal "", out
    assert_match(/prog\.lm:2:7: error\[LUMA-T026\]/, err)
  end

  def test_build_and_exec_round_trip_for_result
    Dir.mktmpdir do |dir|
      src = File.join(dir, "p.lm")
      lbc = File.join(dir, "p.lbc")
      File.write(src, GenericPrograms::PROGRAMS["result ok and err"].first)
      _, err, status = run_luma("build", src, "-o", lbc)
      assert_equal 0, status, err
      out, err, status = run_luma("exec", lbc)
      assert_equal 0, status, err
      assert_equal "16\n", out
      dis, = run_luma("disasm", lbc)
      assert_includes dis, "Result[Int,String]"
    end
  end

  def test_example_result_program_runs
    out, err, status = run_luma("run", "examples/result.lm")
    assert_equal 0, status, err
    assert_equal "42\n", out
  end
end
