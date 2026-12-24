# frozen_string_literal: true

require "minitest/autorun" unless defined?(Minitest::Test)
require "test_helper"

class ParserTest < Minitest::Test
  include LumaTestHelper

  def parse(text)
    Luma::Parser.new(lex(text)).parse
  end

  def shape(text) = parse(text).expression.to_s

  def error_for(text)
    assert_raises(Luma::CompileError) { parse(text) }.diagnostic
  end

  def test_precedence
    assert_equal "Add(Int(1), Mul(Int(2), Int(3)))", shape("1 + 2 * 3")
    assert_equal "Mul(Add(Int(1), Int(2)), Int(3))", shape("(1 + 2) * 3")
  end

  def test_left_associative
    assert_equal "Sub(Sub(Int(10), Int(3)), Int(2))", shape("10-3-2")
    assert_equal "Rem(Div(Int(8), Int(4)), Int(3))", shape("8/4%3")
  end

  def test_unary
    assert_equal "Neg(Int(12))", shape("-12")
    assert_equal "Neg(Pos(Int(1)))", shape("-+1")
    assert_equal "Sub(Int(1), Neg(Int(2)))", shape("1 - -2")
  end

  def test_big_integer
    assert_equal 10**30, parse("1#{'0' * 30}").expression.value
  end

  def test_ast_is_frozen_and_keeps_spans
    program = parse("1 + 2")
    assert_predicate program, :frozen?
    assert_predicate program.expression, :frozen?
    assert_equal [0, 5], [program.span.start_byte, program.span.end_byte]
    assert_equal [4, 5], [program.expression.right.span.start_byte, program.expression.right.span.end_byte]
  end

  def test_paren_span_includes_parens
    span = parse("(1)").expression.span
    assert_equal [0, 3], [span.start_byte, span.end_byte]
  end

  def test_newline_continues_inside_parens_and_after_operator
    assert_equal "Mul(Add(Int(1), Int(2)), Int(3))", shape("(\n1\n+\n2\n) * 3")
    assert_equal "Add(Int(1), Int(2))", shape("1 +\r\n\n2")
  end

  def test_newline_before_operator_does_not_continue
    assert_equal "LUMA-P003", error_for("1\n+ 2").code
  end

  def test_leading_and_trailing_separators_allowed
    assert_equal "Int(1)", shape("\n;1;\n\n")
  end

  def test_two_expressions_rejected_with_position
    diag = error_for("1\n2")
    assert_equal "LUMA-P003", diag.code
    assert_equal 2, diag.primary_span.start_byte
  end

  def test_empty_and_separator_only_rejected
    assert_equal "LUMA-P001", error_for("").code
    assert_equal "LUMA-P001", error_for(" \n ; ").code
  end

  def test_missing_close_paren
    diag = error_for("(1 + 2")
    assert_equal "LUMA-P002", diag.code
    assert_equal 6, diag.primary_span.start_byte
  end

  def test_trailing_tokens_and_dangling_operator
    assert_equal "LUMA-P003", error_for("1 + 2)").code
    assert_equal "LUMA-P001", error_for("1 +").code
    assert_equal "LUMA-P001", error_for("-\n1").code
  end
end
