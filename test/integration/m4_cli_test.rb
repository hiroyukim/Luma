# frozen_string_literal: true

require "minitest/autorun" unless defined?(Minitest::Test)
require "test_helper"
require "json"
require "tmpdir"

# Issue #11 受け入れ条件7: tokens / ast で観察できる。根拠: compiler_blueprint 3.3(例)、ADR 0007・0009。
class M4CLITest < Minitest::Test
  include LumaTestHelper

  EXAMPLE = "examples/functions.lm"

  def test_tokens_shows_keywords_and_operators
    out, err, code = run_luma("tokens", EXAMPLE)
    assert_equal 0, code
    assert_equal "", err
    %w[DEF IDENTIFIER COLON LPAREN RPAREN WHILE LT ASSIGN END EOF].each do |name|
      assert_match(/^#{name}\s/, out, name)
    end
  end

  def test_tokens_json_has_keyword_type
    out, _err, code = run_luma("tokens", "--json", EXAMPLE)
    assert_equal 0, code
    assert_includes JSON.parse(out).map { |t| t["type"] }, "def"
  end

  def test_ast_text_of_spec_example
    out, err, code = run_luma("ast", EXAMPLE)
    assert_equal 0, code
    assert_equal "", err
    assert_equal "Program(Def(square, [Param(x, Int)], Int, Block(Mul(Var(x), Var(x)))), " \
                 "Def(main, [], Int, Block(Assign(a, Call(square, Int(3))), Assign(total, Int(0)), " \
                 "While(Lt(Var(total), Var(a)), Block(Assign(total, Add(Var(total), Int(1))))), Var(total))))\n", out
  end

  def test_ast_json_has_names_children_and_spans
    out, _err, code = run_luma("ast", "--json", EXAMPLE)
    assert_equal 0, code
    square = JSON.parse(out)["children"].first
    assert_equal %w[Def square], square.values_at("type", "name")
    assert_equal(%w[Param TypeRef Block], square["children"].map { |c| c["type"] })
    assert_equal [84, 119], square["span"].values_at("start_byte", "end_byte")
    assert_equal [2, 1], square.values_at("line", "column")
  end

  def test_ast_json_param_has_name_and_type_child
    out, _err, = run_luma("ast", "--json", EXAMPLE)
    param = JSON.parse(out)["children"].first["children"].first
    assert_equal "x", param["name"]
    assert_equal "Int", param["children"].first["name"]
  end

  def test_ast_json_bool_value_is_json_boolean
    Dir.mktmpdir do |dir|
      path = File.join(dir, "b.lm")
      File.write(path, "true")
      out, _err, code = run_luma("ast", "--json", path)
      assert_equal 0, code
      assert_equal true, JSON.parse(out)["children"].first["value"]
    end
  end

  def test_syntax_error_has_position_and_exit_code_two
    Dir.mktmpdir do |dir|
      path = File.join(dir, "bad.lm")
      File.write(path, "def f: Int\n  1\n")
      out, err, code = run_luma("ast", path)
      assert_equal 2, code
      assert_equal "", out
      assert_match(/bad\.lm:3:1: error\[LUMA-P004\]/, err)
    end
  end

  def test_run_reports_unsupported_syntax_instead_of_crashing
    out, err, code = run_luma("run", EXAMPLE)
    assert_equal 2, code
    assert_equal "", out
    assert_match(/does not support/, err)
    refute_match(/\.rb:\d+/, err)
  end
end

# Issue #12: run は型エラーを実行より先に報告する(ADR 0005)。根拠: ADR 0010、diagnostics.md。
class TypecheckCLITest < Minitest::Test
  include LumaTestHelper

  def test_run_reports_type_error_with_code_and_span
    Dir.mktmpdir do |dir|
      path = File.join(dir, "bad.lm")
      File.write(path, "def main: Int\n  true\nend\n")
      out, err, code = run_luma("run", path)
      assert_equal 2, code
      assert_equal "", out
      assert_match(/bad\.lm:2:3: error\[LUMA-T007\]:/, err)
    end
  end

  def test_run_still_computes_arithmetic
    out, _err, code = run_luma("run", "examples/arithmetic.lm")
    assert_equal 0, code
    assert_equal "7\n", out
  end
end
