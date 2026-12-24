# frozen_string_literal: true

require "minitest/autorun" unless defined?(Minitest::Test)
require "require_programs"

# Issue #20 の構文: `require "path"`。根拠: compiler_blueprint 3.6節(読込み行)、ADR 0024 第1節。
class RequireParserM7Test < Minitest::Test
  include RequirePrograms

  def test_require_is_a_keyword_token
    assert_equal %i[require string_begin string_text string_end eof], lex('require "a"').map(&:type)
  end

  def test_require_parses_to_a_require_node_with_the_path
    program = parse("require \"std/io\"\nrequire \"util/math\"\n#{main_of('1')}")
    requires = program.items.grep(Luma::AST::Require)
    assert_equal ["std/io", "util/math"], requires.map(&:path)
    assert_equal "Require(\"std/io\")", requires.first.to_s
  end

  def test_require_span_covers_keyword_and_path
    text = "require \"a/b\"\n#{main_of('1')}"
    req = parse(text).items.first
    assert_equal "require \"a/b\"", text.byteslice(req.span.start_byte, req.span.length)
    assert_equal "\"a/b\"", text.byteslice(req.path_span.start_byte, req.path_span.length)
  end

  def test_require_may_appear_between_definitions
    program = parse("def f: Int\n  1\nend\nrequire \"a\"\n#{main_of('f()')}")
    assert_equal [Luma::AST::Def, Luma::AST::Require, Luma::AST::Def], program.items.map(&:class)
  end

  def test_require_needs_a_plain_string_literal
    ["require", "require 1", "require foo", "require \"a\#{1}\""].each do |src|
      diag = parse_error_of("#{src}\n#{main_of('1')}")
      assert_equal "LUMA-P005", diag.code, src
    end
  end

  def test_require_must_end_the_line
    assert_equal "LUMA-P005", parse_error_of("require \"a\" 1\n#{main_of('1')}").code
  end

  def test_ast_command_shows_require
    out, err, status = run_luma("ast", "examples/requires/main.lm")
    assert_equal 0, status, err
    assert_includes out, 'Require("lib/shapes")'
  end

  def test_require_alone_is_no_longer_an_identifier
    assert_equal "LUMA-P005", parse_error_of("require = 1").code
  end
end
