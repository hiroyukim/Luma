# frozen_string_literal: true

# rubocop:disable Lint/InterpolationCheck -- 対象言語のソースを単引用符のRuby文字列で書くため

require "minitest/autorun" unless defined?(Minitest::Test)
require "test_helper"

# Issue #14 受け入れ条件1(字句): 文字列リテラル、エスケープ、`#{` 補間のトークン化。
# 根拠: compiler_blueprint 3.4(String)、3.6(文字列の行)、ADR 0012。
class LexerM5Test < Minitest::Test
  include LumaTestHelper

  def types(text) = lex(text).map(&:type)

  def error_of(text)
    lex(text)
    flunk "expected a CompileError"
  rescue Luma::CompileError => e
    e.diagnostic
  end

  # 3.6 文字列: 二重引用符のリテラル。
  def test_plain_string_is_begin_text_end
    tokens = lex('"hi"')
    assert_equal %i[string_begin string_text string_end eof], tokens.map(&:type)
    assert_equal ["\"", "hi", "\"", ""], tokens.map(&:lexeme)
  end

  def test_empty_string_has_no_text_token
    assert_equal %i[string_begin string_end eof], types('""')
  end

  # 3.6 文字列: `#` はコメントにしない(3.1 コメント行)。
  def test_hash_inside_string_is_not_a_comment
    assert_equal %i[string_begin string_text string_end eof], types('"a # b"')
  end

  def test_hash_not_followed_by_brace_is_text
    assert_equal %i[string_begin string_text string_end eof], types('"#x"')
  end

  # 3.6 文字列: エスケープ6種は1つのテキスト内に残る(復号はParser)。
  def test_all_escapes_are_accepted_and_kept_raw
    text = '"\\n\\t\\r\\"\\\\\\#"'
    tokens = lex(text)
    assert_equal %i[string_begin string_text string_end eof], tokens.map(&:type)
    assert_equal '\\n\\t\\r\\"\\\\\\#', tokens[1].lexeme
  end

  # 3.6 `\#{` は補間を始めない。
  def test_escaped_hash_brace_is_not_interpolation
    assert_equal %i[string_begin string_text string_end eof], types('"\\#{x}"')
  end

  # 3.6 `#{expr}` は式のトークンを挟む。
  def test_interpolation_token_sequence
    expected = %i[string_begin string_text interp_begin identifier plus integer interp_end string_text string_end eof]
    assert_equal expected, types('"a#{x + 1}b"')
  end

  def test_interpolation_at_start_and_end_has_no_empty_text
    assert_equal %i[string_begin interp_begin integer interp_end string_end eof], types('"#{1}"')
  end

  def test_nested_string_inside_interpolation
    expected = %i[string_begin interp_begin string_begin string_text string_end interp_end string_end eof]
    assert_equal expected, types('"#{"x"}"')
  end

  # 3.4 / CLAUDE.md 6: Spanはバイト位置の半開区間。日本語の本文でずれない。
  def test_spans_are_byte_offsets_with_multibyte_text
    tokens = lex('"あい#{x}"')
    text = tokens.find { |t| t.type == :string_text }
    assert_equal [1, 7], [text.span.start_byte, text.span.end_byte]
    ident = tokens.find { |t| t.type == :identifier }
    assert_equal [9, 10], [ident.span.start_byte, ident.span.end_byte]
    assert_equal [11, 12], [tokens[-2].span.start_byte, tokens[-2].span.end_byte]
  end

  # 診断: 閉じていない文字列(暫定 LUMA-L003)。位置は開き引用符。
  def test_unterminated_string
    diag = error_of('1 + "abc')
    assert_equal "LUMA-L003", diag.code
    assert_equal [4, 5], [diag.primary_span.start_byte, diag.primary_span.end_byte]
  end

  def test_raw_newline_in_string_is_unterminated
    assert_equal "LUMA-L003", error_of("\"a\nb\"").code
    assert_equal "LUMA-L003", error_of("\"a\r\nb\"").code
  end

  def test_unterminated_interpolation
    assert_equal "LUMA-L003", error_of('"a#{1').code
    assert_equal "LUMA-L003", error_of("\"a\#{1\n}\"").code
  end

  # 診断: 未知のエスケープ(暫定 LUMA-L004)。位置はバックスラッシュとその次の文字。
  def test_invalid_escape
    diag = error_of('"a\\qb"')
    assert_equal "LUMA-L004", diag.code
    assert_equal [2, 4], [diag.primary_span.start_byte, diag.primary_span.end_byte]
  end

  def test_invalid_escape_with_multibyte_char_spans_whole_char
    diag = error_of('"\\あ"')
    assert_equal "LUMA-L004", diag.code
    assert_equal [1, 5], [diag.primary_span.start_byte, diag.primary_span.end_byte]
  end

  def test_backslash_at_end_is_unterminated
    assert_equal "LUMA-L003", error_of('"a\\').code
  end

  # 括弧のない `}` は未導入の記号(従来どおりL002)。
  def test_stray_closing_brace_is_unexpected_character
    assert_equal "LUMA-L002", error_of("1 }").code
    assert_equal "LUMA-L002", error_of('"#{1}" }').code
  end

  def test_open_brace_inside_interpolation_is_unexpected
    assert_equal "LUMA-L002", error_of('"#{ { }"').code
  end
end

# rubocop:enable Lint/InterpolationCheck
