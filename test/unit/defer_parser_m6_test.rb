# frozen_string_literal: true

require "minitest/autorun" unless defined?(Minitest::Test)
require "defer_helpers"

# Issue #17 受け入れ条件: `defer do ... end` の構文。根拠: compiler_blueprint 3.4(deferの構文は
# `defer do ... end`)、ADR 0020(`defer` と `do` は予約語。`do` は defer の直後だけ)。
class DeferParserM6Test < Minitest::Test
  include DeferHelpers

  def test_defer_and_do_are_keywords
    types = lex("defer do end").map(&:type)
    assert_equal %i[defer do end eof], types
  end

  def test_parses_defer_statement_with_block_body
    program = parse("def f: Unit\n  defer do\n    x = 1\n    y = 2\n  end\nend\n")
    defer_node = program.items.first.body.statements.first
    assert_instance_of Luma::AST::Defer, defer_node
    assert_equal 2, defer_node.body.statements.length
    assert_equal "Defer(Block(Assign(x, Int(1)), Assign(y, Int(2))))", defer_node.to_s
  end

  def test_one_line_and_empty_bodies
    text = "def f: Unit\n  defer do x = 1 end\n  defer do\n  end\nend\n"
    statements = parse(text).items.first.body.statements
    assert_equal [Luma::AST::Defer, Luma::AST::Defer], statements.map(&:class)
    assert_empty statements.last.body.statements
  end

  def test_span_covers_defer_through_end
    text = "def f: Unit\n  defer do\n    x = 1\n  end\nend\n"
    node = parse(text).items.first.body.statements.first
    assert_equal "defer do\n    x = 1\n  end", text.byteslice(node.span.start_byte, node.span.length)
  end

  def test_defer_without_do_is_p005
    assert_equal "LUMA-P005", parse_error_of("def f: Unit\n  defer\n    x = 1\n  end\nend\n").code
  end

  def test_unclosed_defer_is_p004
    assert_equal "LUMA-P004", parse_error_of("def f: Unit\n  defer do\n    x = 1\nend\n").code
  end

  def test_defer_is_a_statement_not_an_expression
    assert_equal "LUMA-P001", parse_error_of("def f: Unit\n  x = defer do\n  end\nend\n").code
  end

  def test_bare_do_is_not_a_general_block
    assert_equal "LUMA-P001", parse_error_of("def f: Unit\n  do\n  end\nend\n").code
  end
end
