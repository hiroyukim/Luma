# frozen_string_literal: true

require "minitest/autorun" unless defined?(Minitest::Test)
require "test_helper"
require "tmpdir"
require "json"

# Issue #14: 文字列を含むプログラムのCLI(別プロセス、--disable-gems)。根拠: compiler_blueprint 3.4、3.6、10節、ADR 0012。
class StringCLITest < Minitest::Test
  include LumaTestHelper

  def run_text(text, *args)
    Dir.mktmpdir do |dir|
      path = File.join(dir, "prog.lm")
      File.write(path, text)
      return run_luma(*args, path)
    end
  end

  def test_run_prints_interpolated_string_expression
    assert_equal ["a3b\n", "", 0], run_text("\"a\#{1 + 2}b\"\n", "run")
  end

  def test_run_prints_escapes_as_characters
    assert_equal ["x\ty\n", "", 0], run_text("\"x\\ty\"\n", "run")
  end

  def test_main_returns_byte_length_and_scalar_count
    text = "def main: Int\n  s = \"日本\#{1}\"\n  bytesize(s) * 100 + scalar_count(s)\nend\n"
    assert_equal ["703\n", "", 0], run_text(text, "run")
  end

  def test_tokens_command_shows_string_tokens
    out, _err, code = run_text("\"a\#{x}\"\n", "tokens")
    assert_equal 0, code
    names = out.lines.map { |l| l.split.first }
    assert_equal %w[STRING_BEGIN STRING_TEXT INTERP_BEGIN IDENTIFIER INTERP_END STRING_END NEWLINE EOF], names
  end

  def test_ast_command_text_and_json
    out, _err, code = run_text("\"a\#{x}\"\n", "ast")
    assert_equal [0, "Program(Interp(Str(\"a\"), Var(x)))\n"], [code, out]
    json, _err, code = run_text("\"a\"\n", "ast", "--json")
    assert_equal 0, code
    assert_equal "a", JSON.parse(json)["children"][0]["value"]
  end

  def test_type_error_is_reported_with_code_and_position
    out, err, code = run_text("def main: Int\n  b: Bytes = \"a\"\n  0\nend\n", "run")
    assert_equal ["", 2], [out, code]
    assert_match(/LUMA-T001/, err)
    assert_match(/prog\.lm:2:/, err)
  end

  def test_lexical_error_exit_code
    _out, err, code = run_text("\"a\\q\"\n", "run")
    assert_equal 2, code
    assert_match(/LUMA-L004/, err)
    assert_match(/:1:3/, err)
  end

  def test_trap_in_interpolation_exits_one
    _out, err, code = run_text("\"\#{1 / 0}\"\n", "run")
    assert_equal 1, code
    assert_match(/LUMA-R001/, err)
  end

  def test_example_file
    out, err, code = run_luma("run", "examples/strings.lm")
    assert_equal ["", 0], [err, code]
    assert_equal "34\n", out
  end
end
