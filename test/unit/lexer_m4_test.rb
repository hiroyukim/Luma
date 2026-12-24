# frozen_string_literal: true

require "minitest/autorun" unless defined?(Minitest::Test)
require "test_helper"

# Issue #11 受け入れ条件1: 識別子・キーワード・比較・&&/||・Bool/Unitリテラルのトークン化。
# 根拠: compiler_blueprint 3.1(識別子規則)、3.6(キーワード)、ADR 0005/0008。
class LexerM4Test < Minitest::Test
  include LumaTestHelper

  def types(text) = lex(text).map(&:type)

  def test_ascii_identifier
    tokens = lex("_a1 Bc9")
    assert_equal %i[identifier identifier eof], tokens.map(&:type)
    assert_equal ["_a1", "Bc9", ""], tokens.map(&:lexeme)
  end

  def test_keywords_are_distinct_token_types
    text = "def if elsif else while end return true false"
    assert_equal %i[def if elsif else while end return true_literal false_literal eof], types(text)
  end

  def test_keyword_prefix_is_still_an_identifier
    assert_equal %i[identifier identifier identifier eof], types("define iffy ending")
    assert_equal %i[identifier eof], types("True")
  end

  def test_comparison_and_logical_operators_adr0005
    text = "== != < <= > >= && ||"
    assert_equal %i[eq ne lt le gt ge and_and or_or eof], types(text)
  end

  def test_assign_colon_comma_tokens
    assert_equal %i[identifier colon identifier assign integer comma eof], types("x: Int = 1,")
  end

  def test_longest_match_of_operators
    assert_equal %i[le assign eof], types("<==")
    assert_equal %i[eq assign eof], types("===")
  end

  def test_unit_literal_is_two_tokens_adr0008
    assert_equal %i[lparen rparen eof], types("()")
  end

  def test_spans_of_identifier_and_operator
    tokens = lex("ab <= c")
    assert_equal([[0, 2], [3, 5], [6, 7]], tokens.first(3).map { |t| [t.span.start_byte, t.span.end_byte] })
  end

  def test_lone_bang_amp_pipe_are_lexical_errors
    %w[! & |].each do |ch|
      err = assert_raises(Luma::CompileError) { lex("1 #{ch} 2") }
      assert_equal "LUMA-L002", err.diagnostic.code, ch
      assert_equal [2, 3], [err.diagnostic.primary_span.start_byte, err.diagnostic.primary_span.end_byte]
    end
  end

  def test_non_ascii_identifier_is_rejected
    err = assert_raises(Luma::CompileError) { lex("あ = 1") }
    assert_equal "LUMA-L002", err.diagnostic.code
  end
end
