# frozen_string_literal: true

require "minitest/autorun" unless defined?(Minitest::Test)
require "test_helper"
require "tmpdir"

# Issue #13 受け入れ条件4: `luma run` が `def main: Int` の戻り値を表示する(OS終了コードには使わない)。
# 根拠: compiler_blueprint 3.3節(エントリポイント)、10節(終了コード)、ADR 0011。
class RunM4CLITest < Minitest::Test
  include LumaTestHelper

  def run_text(text, *flags)
    Dir.mktmpdir do |dir|
      path = File.join(dir, "prog.lm")
      File.write(path, text)
      return run_luma("run", *flags, path)
    end
  end

  def test_run_prints_main_return_value_and_exits_zero
    out, err, code = run_luma("run", "examples/functions.lm")
    assert_equal ["9\n", "", 0], [out, err, code]
  end

  def test_main_value_is_not_the_exit_code
    out, _err, code = run_text("def main: Int\n  42\nend\n")
    assert_equal ["42\n", 0], [out, code]
  end

  def test_negative_and_big_values_are_printed
    assert_equal "-5\n", run_text("def main: Int\n  0 - 5\nend\n").first
    assert_equal "1267650600228229401496703205376\n",
                 run_text("def main: Int\n  2 * 633825300114114700748351602688\nend\n").first
  end

  def test_expression_programs_still_run_and_show_bool
    assert_equal "7\n", run_luma("run", "examples/arithmetic.lm").first
    Dir.mktmpdir do |dir|
      path = File.join(dir, "e.lm")
      File.write(path, "1 < 2")
      assert_equal ["true\n", "", 0], run_luma("run", path)
    end
  end

  def test_trace_goes_to_stderr_and_shows_frames
    out, err, code = run_luma("run", "--trace", "examples/functions.lm")
    assert_equal ["9\n", 0], [out, code]
    assert_match(/CALL/, err)
    assert_match(/RETURN/, err)
    assert_match(/square/, err)
  end

  def test_division_by_zero_in_function_exits_one_with_position
    text = "def f(d: Int): Int\n  10 / d\nend\ndef main: Int\n  f(0)\nend\n"
    out, err, code = run_text(text)
    assert_equal [1, ""], [code, out]
    assert_match(/prog\.lm:2:3: error\[LUMA-R001\]/, err)
  end

  def test_recursion_limit_exits_one_with_r002_and_position
    out, err, code = run_text("def f(n: Int): Int\n  f(n + 1)\nend\ndef main: Int\n  f(0)\nend\n")
    assert_equal [1, ""], [code, out]
    assert_match(/prog\.lm:2:3: error\[LUMA-R002\]/, err)
    refute_match(/\.rb:\d+/, err)
  end

  def test_missing_main_is_a_compile_error
    out, err, code = run_text("def f: Int\n  1\nend\n")
    assert_equal [2, ""], [code, out]
    assert_match(/error\[LUMA-T012\]/, err)
  end

  def test_main_with_parameters_or_non_int_return_is_rejected
    assert_match(/LUMA-T012/, run_text("def main(x: Int): Int\n  x\nend\n")[1])
    assert_match(/LUMA-T012/, run_text("def main: Bool\n  true\nend\n")[1])
    assert_match(/LUMA-T012/, run_text("def main: Result[Unit, String]\n  Ok(())\nend\n")[1]) # Errorだけ(ADR 0025)
  end

  def test_type_error_still_reported_before_running
    _out, err, code = run_text("def main: Int\n  true\nend\n")
    assert_equal 2, code
    assert_match(/LUMA-T007/, err)
  end
end
