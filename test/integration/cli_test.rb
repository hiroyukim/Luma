# frozen_string_literal: true

require "minitest/autorun" unless defined?(Minitest::Test)
require "test_helper"
require "json"
require "tmpdir"

class CLITest < Minitest::Test
  include LumaTestHelper

  def test_tokens_prints_to_stdout_and_exits_zero
    out, err, code = run_luma("tokens", "examples/arithmetic.lm")
    assert_equal 0, code
    assert_equal "", err
    assert_includes out, "INTEGER   2:1 [18,19)"
    assert_includes out, "EOF"
  end

  def test_tokens_json
    out, _err, code = run_luma("tokens", "--json", "examples/arithmetic.lm")
    assert_equal 0, code
    list = JSON.parse(out)
    assert_equal "eof", list.last["type"]
    assert_equal %w[type lexeme span line column].sort, list.first.keys.sort
  end

  def test_lexical_error_goes_to_stderr_with_exit_code_two
    Dir.mktmpdir do |dir|
      path = File.join(dir, "bad.lm")
      File.write(path, "1 @ 2")
      out, err, code = run_luma("tokens", path)
      assert_equal 2, code
      assert_equal "", out
      assert_match(/bad\.lm:1:3: error\[LUMA-L002\]/, err)
    end
  end

  def test_ast_is_reported_as_not_implemented
    out, err, code = run_luma("ast", "examples/arithmetic.lm")
    assert_equal 2, code
    assert_equal "", out
    assert_includes err, "not implemented"
  end

  def test_missing_file_and_bad_usage
    assert_equal 2, run_luma("tokens", "no/such.lm")[2]
    assert_equal 2, run_luma[2]
    assert_equal 2, run_luma("bogus")[2]
  end

  def test_run_prints_value
    out, err, code = run_luma("run", "examples/arithmetic.lm")
    assert_equal 0, code
    assert_equal "7\n", out
    assert_equal "", err
  end

  def test_run_division_by_zero_is_trap_with_exit_code_one
    Dir.mktmpdir do |dir|
      path = File.join(dir, "zero.lm")
      File.write(path, "1 + 4 / 0")
      out, err, code = run_luma("run", path)
      assert_equal 1, code
      assert_equal "", out
      assert_match(/zero\.lm:1:5: error\[LUMA-R001\]/, err)
    end
  end

  def test_run_syntax_error_is_exit_code_two
    Dir.mktmpdir do |dir|
      path = File.join(dir, "bad.lm")
      File.write(path, "1 +")
      assert_equal 2, run_luma("run", path)[2]
    end
  end

  def test_run_trace_goes_to_stderr_and_does_not_change_stdout_or_exit_code
    plain = run_luma("run", "examples/arithmetic.lm")
    traced = run_luma("run", "--trace", "examples/arithmetic.lm")
    assert_equal plain[0], traced[0]
    assert_equal plain[2], traced[2]
    assert_equal "", plain[1]
    assert_match(/0000 CONST 0\s+=> \[1\]/, traced[1])
    assert_match(/=> \[7\]/, traced[1])
  end

  def test_run_trace_on_trap_keeps_stdout_and_exit_code
    Dir.mktmpdir do |dir|
      path = File.join(dir, "zero.lm")
      File.write(path, "1 / 0")
      plain = run_luma("run", path)
      traced = run_luma("run", "--trace", path)
      assert_equal [plain[0], plain[2]], [traced[0], traced[2]]
      assert_includes traced[1], "trap LUMA-R001"
    end
  end
end
