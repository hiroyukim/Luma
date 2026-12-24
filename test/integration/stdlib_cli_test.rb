# frozen_string_literal: true

require "minitest/autorun" unless defined?(Minitest::Test)
require "enum_cli_helpers"

# Issue #25 のCLI: 別プロセスで実行し、stdout・stderr・終了コードを確認する。
# 根拠: compiler_blueprint 104行(Err は診断と終了1、Unit/Ok は値を表示せず終了0)、9節(行数プログラム)、ADR 0025。
class StdlibCLITest < Minitest::Test
  include EnumCLIHelpers

  def test_lines_example_prints_the_line_count_and_exits_zero
    out, err, status = run_luma("run", "examples/lines/main.lm")
    assert_equal 0, status, err
    assert_equal "3\n", out
    assert_equal "", err
  end

  def test_missing_file_is_err_and_exits_one
    text = "require \"std/fs\"\nrequire \"std/io\"\n\ndef main: Result[Unit, Error]\n  " \
           "text = try(Std::FS.read_text(\"/nonexistent/input.txt\"))\n  puts(text)\n  Ok(())\nend\n"
    out, err, status = run_text(text, "run")
    assert_equal 1, status
    assert_equal "", out
    assert_equal "error: cannot read /nonexistent/input.txt: No such file or directory\n", err
  end

  def test_ok_unit_prints_no_value_and_exits_zero
    out, err, status = run_text("require \"std/error\"\ndef main: Result[Unit, Error]\n  Ok(())\nend\n", "run")
    assert_equal [0, "", ""], [status, out, err]
  end

  def test_main_unit_prints_no_value
    out, err, status = run_text("require \"std/io\"\ndef main: Unit\n  puts(\"x\")\nend\n", "run")
    assert_equal [0, "x\n", ""], [status, out, err]
  end

  def test_main_must_be_int_unit_or_result_unit_error
    _out, err, status = run_text("def main: Bool\n  true\nend\n", "run")
    assert_equal 2, status
    assert_match(/LUMA-T012/, err)
  end

  def test_build_and_exec_report_err_with_exit_one
    text = "require \"std/fs\"\ndef main: Result[Unit, Error]\n  " \
           "text = try(Std::FS.read_text(\"/nonexistent/x\"))\n  Ok(())\nend\n"
    Dir.mktmpdir do |dir|
      src = File.join(dir, "p.lm")
      lbc = File.join(dir, "p.lbc")
      File.write(src, text)
      _o, err, status = run_luma("build", src, "-o", lbc)
      assert_equal 0, status, err
      _o, err, status = run_luma("exec", lbc)
      assert_equal 1, status
      assert_match(/\Aerror: cannot read/, err)
    end
  end
end
