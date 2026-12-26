# frozen_string_literal: true

require "minitest/autorun" unless defined?(Minitest::Test)
require "enum_cli_helpers"
require "json"

# Issue #73: 境界つき型パラメータの CLI(別プロセス、--disable-gems)。根拠: ADR 0080、ADR 0085(暫定)。
class BoundedTypeParamsCLITest < Minitest::Test
  include EnumCLIHelpers

  BOUNDED = "def f[T: Shape](x: T): Int\n  1\nend\n"

  def test_ast_json_has_bounds_and_exits_zero
    out, err, status = run_text(BOUNDED, "ast", "--json")
    assert_equal [0, ""], [status, err]
    definition = JSON.parse(out)["children"].first
    assert_equal({ "T" => "Shape" }, definition["bounds"])
    assert_equal "TypeRef", definition["children"].first["type"]
  end

  def test_ast_text_shows_the_bound
    out, err, status = run_text(BOUNDED, "ast")
    assert_equal [0, ""], [status, err]
    assert_includes out, "Shape"
  end

  def test_multiple_bounds_are_reported_with_position
    out, err, status = run_text("def f[T: A + B](x: T): Int\n  1\nend\n", "ast")
    assert_equal [2, ""], [status, out]
    assert_match(/prog\.lm:1:12: error\[LUMA-P008\]/, err)
  end

  def test_run_rejects_a_bounded_declaration_as_unsupported
    out, err, status = run_text("#{BOUNDED}def main: Int\n  f[Int](1)\nend\n", "run")
    assert_equal [2, ""], [status, out]
    assert_match(/prog\.lm:1:10: error\[LUMA-T070\].*not supported yet/, err)
  end

  # 境界のない既存の ast 出力は変わらない(Issue #73 受け入れ条件2)。全 examples のバイト比較は実装時に手元で行い
  # (報告に記載)、ここでは、ジェネリックな関数を含む例に `bounds` が現れないことだけを軽く検査する。
  def test_generic_example_ast_json_has_no_bounds_key
    out, _err, status = run_luma("ast", File.join(ROOT, "examples/generics.lm"), "--json")
    assert_equal 0, status
    refute_includes out, "\"bounds\""
  end
end
