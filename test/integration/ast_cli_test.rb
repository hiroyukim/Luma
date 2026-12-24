# frozen_string_literal: true

require "minitest/autorun" unless defined?(Minitest::Test)
require "test_helper"
require "json"
require "tmpdir"

class ASTCLITest < Minitest::Test
  include LumaTestHelper

  def test_ast_text
    out, err, code = run_luma("ast", "examples/arithmetic.lm")
    assert_equal 0, code
    assert_equal "", err
    assert_equal "Program(Add(Int(1), Mul(Int(2), Int(3))))\n", out
  end

  def test_ast_json_has_type_span_children
    out, _err, code = run_luma("ast", "--json", "examples/arithmetic.lm")
    assert_equal 0, code
    root = JSON.parse(out)
    assert_equal "Program", root["type"]
    add = root["children"].first
    types = add["children"].map { |c| c["type"] }
    assert_equal %w[Int Mul], types
    one = add["children"].first
    assert_equal "1", one["value"]
    assert_equal [], one["children"]
    assert_equal({ "start_byte" => 18, "end_byte" => 19 }, one["span"].slice("start_byte", "end_byte"))
    assert_equal [2, 1], [one["line"], one["column"]]
  end

  def test_ast_syntax_error_goes_to_stderr_with_exit_code_two
    Dir.mktmpdir do |dir|
      path = File.join(dir, "bad.lm")
      File.write(path, "1 +")
      out, err, code = run_luma("ast", path)
      assert_equal 2, code
      assert_equal "", out
      assert_match(/bad\.lm:\d+:\d+: error\[LUMA-P001\]/, err)
    end
  end
end
