# frozen_string_literal: true

require "minitest/autorun" unless defined?(Minitest::Test)
require "test_helper"

class LexerTest < Minitest::Test
  include LumaTestHelper

  def types(text)
    lex(text).map(&:type)
  end

  def test_arithmetic_tokens
    assert_equal %i[integer plus integer star integer eof], types("1 + 2 * 3")
    assert_equal %i[lparen integer rparen percent slash minus eof], types("(1)%/-")
  end

  def test_sign_is_separate_from_integer
    toks = lex("-12")
    assert_equal %i[minus integer eof], toks.map(&:type)
    assert_equal "12", toks[1].lexeme
  end

  def test_empty_input_has_only_eof
    assert_equal %i[eof], types("")
  end

  def test_newline_is_kept_and_semicolon_is_token
    assert_equal %i[integer newline integer semicolon eof], types("1\n2;")
  end

  def test_crlf_is_single_newline_with_real_byte_span
    nl = lex("1\r\n2")[1]
    assert_equal :newline, nl.type
    assert_equal [1, 3], [nl.span.start_byte, nl.span.end_byte]
  end

  def test_comment_does_not_swallow_newline
    assert_equal %i[integer newline integer eof], types("1 # c\n2")
    assert_equal %i[integer newline eof], types("1 # c\r\n")
  end

  def test_position_after_japanese_comment
    s = source("# 日本語\n12")
    two = Luma::Lexer.new(s).tokens.find { |t| t.type == :integer }
    assert_equal [12, 14], [two.span.start_byte, two.span.end_byte]
    assert_equal [2, 1], s.location(two.span.start_byte).to_a
  end

  def test_big_integer_lexeme_is_preserved
    big = "9" * 40
    assert_equal big, lex(big).first.lexeme
  end

  def test_unexpected_character_diagnostic
    err = assert_raises(Luma::CompileError) { lex("1 @ 2") }
    assert_equal "LUMA-L002", err.diagnostic.code
    assert_equal [2, 3], [err.diagnostic.primary_span.start_byte, err.diagnostic.primary_span.end_byte]
  end

  def test_multibyte_unexpected_character_span_covers_whole_scalar
    err = assert_raises(Luma::CompileError) { lex("1 あ") }
    assert_equal [2, 5], [err.diagnostic.primary_span.start_byte, err.diagnostic.primary_span.end_byte]
  end

  def test_lone_cr_is_rejected
    assert_equal "LUMA-L002", assert_raises(Luma::CompileError) { lex("1\r2") }.diagnostic.code
  end

  def test_invalid_utf8_is_diagnosed_at_offending_byte
    s = Luma::SourceFile.new(path: "x.lm", text: "1 \xFF".b)
    err = assert_raises(Luma::CompileError) { Luma::Lexer.new(s).tokens }
    assert_equal "LUMA-L001", err.diagnostic.code
    assert_equal 2, err.diagnostic.primary_span.start_byte
    assert_equal "x.lm:1:3: error[LUMA-L001]: invalid UTF-8 byte sequence", err.diagnostic.format(s)
  end
end
