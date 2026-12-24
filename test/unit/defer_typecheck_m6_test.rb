# frozen_string_literal: true

require "minitest/autorun" unless defined?(Minitest::Test)
require "defer_helpers"

# Issue #17 受け入れ条件: deferの本体はUnitで、return/tryを禁止する。
# 根拠: compiler_blueprint 3.4(本体はUnitでreturn/tryを禁止)、ADR 0016・0020(T040 deferの本体のtry)、ADR 0020
# (T027 本体がUnitでない、T028 本体のreturn、T029 関数の外・本体の中のdefer)。
class DeferTypecheckM6Test < Minitest::Test
  include DeferHelpers

  def fn(body, ret: "Unit") = "def f(x: Int): #{ret}\n#{body.lines.map { |l| "  #{l}" }.join}end\n#{main_of('0')}"

  def test_accepts_unit_body_in_a_function
    assert check(fn("defer do\n  y = x + 1\nend\n"))
    assert check(fn("defer do\nend\n"))
  end

  def test_accepts_defer_inside_if_while_and_case_arms
    assert check(fn("if x > 0\n  defer do\n  end\nend\nwhile x > 100\n  defer do\n  end\nend\n"))
    assert check(fn("case Some(x)\nin Some(v)\n  defer do\n    w = v\n  end\nin None\n  defer do\n  end\nend\n"))
  end

  def test_defer_statement_has_unit_type
    assert_equal :Unit, check(fn("defer do\nend\n")).children.first.children.first.children.first.type
  end

  def test_body_may_read_outer_locals_assigned_before
    assert check(fn("h = x\ndefer do\n  y = h\nend\n"))
  end

  def test_return_in_body_is_t028
    text = fn("defer do\n  return 1\nend\n", ret: "Int")
    error = error_of(text)
    assert_equal "LUMA-T028", error.code
    assert_equal "return 1", span_text(text, error)
    assert_equal "LUMA-T028", error_of(fn("defer do\n  return\nend\n")).code
  end

  def test_return_in_nested_if_inside_body_is_t028
    assert_equal "LUMA-T028", error_of(fn("defer do\n  if x > 0\n    return\n  end\nend\n")).code
  end

  def test_try_in_body_is_t040_even_in_a_result_function
    text = fn("defer do\n  y = try(Ok(1))\nend\nOk(1)\n", ret: "Result[Int, String]")
    error = error_of(text)
    assert_equal "LUMA-T040", error.code
    assert_equal "try(Ok(1))", span_text(text, error)
    assert_equal "LUMA-T040", error_of(fn("defer do\n  y = try(Ok(1))\nend\n")).code # Resultを返さない関数でもT040
  end

  def test_non_unit_body_is_t027
    text = fn("defer do\n  x + 1\nend\n")
    error = error_of(text)
    assert_equal "LUMA-T027", error.code
    assert_equal "x + 1", span_text(text, error)
    assert_equal "LUMA-T027", error_of(fn("defer do\n  true\nend\n")).code
  end

  def test_defer_outside_function_is_t029
    assert_equal "LUMA-T029", error_of("if true\n  defer do\n  end\nend\n").code
  end

  def test_nested_defer_in_body_is_t029
    assert_equal "LUMA-T029", error_of(fn("defer do\n  defer do\n  end\nend\n")).code
  end

  def test_body_reads_must_be_assigned_before_the_defer
    error = error_of(fn("defer do\n  y = z\nend\nz = 1\n"))
    assert_equal "LUMA-T002", error.code
    assert_equal "LUMA-T003", error_of(fn("if x > 0\n  z = 1\nend\ndefer do\n  y = z\nend\n")).code
  end

  def test_names_assigned_inside_the_body_do_not_leak
    assert_equal "LUMA-T002", error_of(fn("defer do\n  y = 1\nend\nw = y\n")).code
  end

  def test_body_cannot_change_a_variables_type
    assert_equal "LUMA-T004", error_of(fn("defer do\n  x = true\nend\n")).code
  end

  def test_function_still_must_return_after_defer
    assert_equal "LUMA-T007", error_of(fn("defer do\nend\n", ret: "Int")).code
  end
end
