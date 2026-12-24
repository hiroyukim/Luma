# frozen_string_literal: true

require "minitest/autorun" unless defined?(Minitest::Test)
require "block_helpers"

# Issue #23: 字句・構文。根拠: compiler_blueprint 3.6(ブロックは `items.each do |item| ... end`、直前の呼出しに結びつける。
# `f(g()) do ... end` はfへ渡す。波括弧ブロックは導入しない)、ADR 0016 第3節(関数型は `(Int) -> Int`)、ADR 0021。
class BlockParserM7Test < Minitest::Test
  include BlockHelpers

  def body_of(text) = parse(text).items.first.body.statements

  def test_lexer_has_pipe_and_arrow_and_keeps_or_or
    assert_equal %i[pipe identifier pipe eof], lex("|x|").map(&:type)
    assert_equal %i[arrow eof], lex("->").map(&:type)
    assert_equal %i[or_or eof], lex("||").map(&:type)
    assert_equal %i[integer minus integer eof], lex("1 - 2").map(&:type)
  end

  def test_do_block_attaches_to_a_call_with_params_and_body
    call = body_of("def f: Unit\n  times(3) do |i|\n    x = i\n  end\nend\n").first
    assert_instance_of Luma::AST::Call, call
    assert_equal "times", call.name
    assert_equal 1, call.arguments.length
    assert_equal ["i"], call.block.params.map(&:name)
    assert_equal 1, call.block.body.statements.length
  end

  def test_block_and_call_spans_cover_the_do_block
    text = "def f: Unit\n  times(3) do |i|\n    x = i\n  end\nend\n"
    call = parse(text).items.first.body.statements.first
    assert_equal "do |i|\n    x = i\n  end", text.byteslice(call.block.span.start_byte, call.block.span.length)
    assert_equal call.block.span.end_byte, call.span.end_byte # 呼出し全体のSpanはブロックまで含む
  end

  def test_one_line_block_and_zero_param_block
    call = body_of("def f: Unit\n  g() do |a, b| a + b end\nend\n").first
    assert_equal %w[a b], call.block.params.map(&:name)
    call = body_of("def f: Unit\n  g() do\n    1\n  end\nend\n").first
    assert_empty call.block.params
  end

  def test_block_binds_to_the_outer_call_in_f_of_g
    call = body_of("def f: Unit\n  f(g()) do |x| x end\nend\n").first
    assert_equal "f", call.name
    refute_nil call.block
    assert_nil call.arguments.first.block
  end

  def test_method_call_takes_a_block
    node = body_of("def f: Unit\n  items.each do |item| item end\nend\n").first
    assert_instance_of Luma::AST::MethodCall, node
    assert_equal "each", node.name
    assert_equal ["item"], node.block.params.map(&:name)
  end

  def test_function_type_in_a_parameter
    param = parse("def f(b: (Int, Bool) -> String, c: () -> Unit): Int\n  1\nend\n").items.first.params
    assert_instance_of Luma::AST::FuncTypeRef, param[0].type
    assert_equal %w[Int Bool], param[0].type.params.map(&:name)
    assert_equal "String", param[0].type.return_type.name
    assert_empty param[1].type.params
  end

  def test_ast_json_contains_do_block_and_params
    ast = parse("def f: Unit\n  g(1) do |x| x end\nend\n")
    json = Luma::ASTPrinter.new(source("def f: Unit\n  g(1) do |x| x end\nend\n")).to_h(ast)
    call = json[:children][0][:children].last[:children].first
    assert_equal "Call", call[:type]
    assert_equal(%w[Int DoBlock], call[:children].map { |c| c[:type] })
    assert_equal(%w[BlockParam Block], call[:children][1][:children].map { |c| c[:type] })
  end

  def test_missing_end_of_a_do_block_is_p004
    assert_equal "LUMA-P004", parse_error_of("def f: Unit\n  g() do |x|\n    x\nend\n").code
  end

  def test_unclosed_block_params_are_p005
    assert_equal "LUMA-P005", parse_error_of("def f: Unit\n  g() do |x\n    x\n  end\nend\n").code
    assert_equal "LUMA-P005", parse_error_of("def f: Unit\n  g() do |1|\n    x\n  end\nend\n").code
  end

  def test_do_after_a_non_call_is_a_syntax_error_and_braces_are_not_blocks
    assert_equal "LUMA-P003", parse_error_of("def f: Unit\n  x do |y| y end\nend\n").code
    assert_equal "LUMA-L002", parse_error_of("def f: Unit\n  g() { |y| y }\nend\n").code
  end

  def test_do_on_the_next_line_does_not_attach
    assert_equal "LUMA-P001", parse_error_of("def f: Unit\n  g()\n  do |y| y end\nend\n").code
  end

  def test_defer_do_is_still_a_defer
    assert_instance_of Luma::AST::Defer, body_of("def f: Unit\n  defer do\n  end\nend\n").first
  end
end
