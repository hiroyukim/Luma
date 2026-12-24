# frozen_string_literal: true

require "minitest/autorun" unless defined?(Minitest::Test)
require "test_helper"
require "tmpdir"

# Issue #14(Array): CLI(別プロセス、--disable-gems)。根拠: compiler_blueprint 3.4(範囲外はtrap)、3.6、10節、
# 13節(差分検証)、ADR 0017(R003、`.lbc` の array_types)、ADR 0015。
class ArrayCLITest < Minitest::Test
  include LumaTestHelper

  PROGRAM = <<~LUMA
    def main: Int
      values = [1, 2, 3]
      values.push(4)
      values.set(0, 10)
      values[0] + values[3]
    end
  LUMA

  TRAP_PROGRAM = "def main: Int\n  xs = [1, 2]\n  xs[2]\nend\n"

  def run_text(text, *args)
    Dir.mktmpdir do |dir|
      path = File.join(dir, "prog.lm")
      File.write(path, text)
      return run_luma(*args, path)
    end
  end

  def test_run_prints_value
    assert_equal ["14\n", "", 0], run_text(PROGRAM, "run")
  end

  def test_example_file_runs
    out, err, code = run_luma("run", File.join(ROOT, "examples/arrays.lm"))
    assert_equal ["", 0], [err, code]
    assert_equal "90\n", out
  end

  def test_out_of_range_reports_diagnostic_with_position_and_exit_one
    out, err, code = run_text(TRAP_PROGRAM, "run")
    assert_equal ["", 1], [out, code]
    assert_match(/prog\.lm:3:3: error\[LUMA-R003\]/, err)
  end

  def test_gc_stress_gives_the_same_answer
    assert_equal ["14\n", "", 0], run_text(PROGRAM, "run", "--gc-stress")
    _, err, code = run_text(TRAP_PROGRAM, "run", "--gc-stress")
    assert_equal 1, code
    assert_includes err, "LUMA-R003"
  end

  def test_expression_mode_prints_an_array
    assert_equal ["[1, 2, 3]\n", "", 0], run_text("[1, 2, 3]", "run")
  end

  def test_type_error_exits_2_with_code
    out, err, code = run_text("def main: Int\n  xs = [1]\n  xs.push(true)\n  0\nend\n", "run")
    assert_equal ["", 2], [out, code]
    assert_includes err, "LUMA-T001"
  end

  def test_ast_json_includes_array_nodes
    out, _, code = run_text(PROGRAM, "ast", "--json")
    assert_equal 0, code
    assert_includes out, "\"ArrayLit\""
    assert_includes out, "\"MethodCall\""
    assert_includes out, "\"Index\""
  end
end
