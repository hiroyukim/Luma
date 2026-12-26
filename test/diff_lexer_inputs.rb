# frozen_string_literal: true

# Issue #65(SH2): Lexer の差分テストで使う、境界・エラー入力(バイト列そのまま)。C0 の観察結果を基準に C1 と比べる。
# 根拠: docs/spec/self_hosting.md 7節(SH2)、Issue #65 の「必要なテスト」(空入力、末尾改行なし、CRLF、多バイト文字・絵文字、
# 不正UTF-8、未終端文字列、巨大整数)。各入力の意味は DiffLexerInputs::EXPECTED(診断code・終了コード)で別に固定する。
module DiffLexerInputs
  BIG_INT = "123456789012345678901234567890123456789012345678901234567890123456789012345678901234567890"

  SOURCES = {
    "empty" => "",
    "only_newline" => "\n",
    "no_trailing_newline" => "x = 1",
    "crlf" => "a = 1\r\nb = 2 # c\r\n\r\nend\r\n",
    "lone_cr" => "a\rb\n",
    "cr_at_eof" => "a\r",
    "multibyte_string" => "s = \"あいう😀\" + \"é\"\nt = 1\n",
    "multibyte_comment" => "# 日本語 😀 comment\nx = 1\n",
    "emoji_then_tokens" => "s = \"😀😀\" ; y = 2\n",
    "unexpected_multibyte" => "x = 1 あ\n",
    "unexpected_emoji" => "x = 😀\n",
    "unexpected_after_multibyte_line" => "s = \"あい\" @\n",
    "invalid_utf8_ff" => "x = \xFF\n".b,
    "invalid_utf8_truncated" => "x = \"a\xE3\x81".b,
    "invalid_utf8_overlong" => "ab\xC0\x80\n".b,
    "invalid_utf8_surrogate" => "a\n\xED\xA0\x80\n".b,
    "invalid_utf8_after_multibyte" => "あ\xFE\n".b,
    "unterminated_eof" => "s = \"abc",
    "unterminated_newline" => "s = \"abc\nx = 1\n",
    "unterminated_cr" => "s = \"abc\r\n",
    "unterminated_interp_eof" => "s = \"a\#{1",
    "unterminated_interp_newline" => "s = \"a\#{1\n}\"\n",
    "unterminated_nested" => "\"a\#{\"b\#{1}\n",
    "invalid_escape" => "s = \"a\\qb\"\n",
    "invalid_escape_multibyte" => "s = \"\\あ\"\n",
    "escape_backslash_eof" => "s = \"abc\\",
    "escape_backslash_newline" => "s = \"abc\\\n\"\n",
    "huge_integer" => "x = #{BIG_INT}\ny = #{BIG_INT} * #{BIG_INT}\n",
    "integer_then_identifier" => "12abc 0x1 007\n",
    "semicolons_comments" => "a = 1; b = 2 # c ; d\n;;\n# only\n",
    "comment_with_lone_cr" => "# a\rb\nc\n",
    "operators" => "+ - * / % ( ) ; : , = < > . [ ] | == != <= >= && || -> :: => ===\n",
    "bang_alone" => "a ! b\n",
    "ampersand_alone" => "a & b\n",
    "open_brace" => "a { b\n",
    "close_brace_outside" => "a } b\n",
    "keywords_and_identifiers" => "def defx _def if elsif else while end return true false struct enum case in try " \
                                  "defer do module require interface impl Int a_1 _ __x9 iff\n",
    "nested_interpolation" => "\"a\#{\"b\#{1 + 2}c\"}d\" \"\#{x}\"\n",
    "interpolation_unexpected" => "\"x\#{ @ }\"\n",
    "escapes" => "s = \"\\n\\t\\r\\\"\\\\\\\#{x}\"\n",
    "hash_in_string" => "s = \"a#b \#$c \#@d #\"\n",
    "control_chars_in_string" => "s = \"a\tb\x01c\x7F\"\n".b,
    "c1_and_line_separator_in_string" => "s = \"a\u0085b\u2028c\u2029d\u200B\u00AD\uFEFF\"\n",
    "private_use_and_astral_in_string" => "s = \"\uE000\u{1F600}\u{10FFFD}\u{10FFFF}\uFFFE\uFDD0x\"\n",
    "nul_byte" => "a\0b\n".b,
    "bom" => "\uFEFFx = 1\n",
    "many_newlines" => "a +\n  b\n\n\n  c\n",
    "tab_indent" => "\tdef f\n\t\tx\n\tend\n",
    "long_line" => "x = #{(['1'] * 300).join(' + ')}\n"
  }.freeze

  # 診断を出すべき入力の、期待する [code, 行, 列]。仕様(C0のLexerの規則)から手で決めた値で、C0の出力とは別に固定する。
  EXPECTED = {
    "lone_cr" => ["LUMA-L002", 1, 2],
    "cr_at_eof" => ["LUMA-L002", 1, 2],
    "unexpected_multibyte" => ["LUMA-L002", 1, 7],
    "unexpected_emoji" => ["LUMA-L002", 1, 5],
    "unexpected_after_multibyte_line" => ["LUMA-L002", 1, 10],
    "invalid_utf8_ff" => ["LUMA-L001", 1, 5],
    "invalid_utf8_truncated" => ["LUMA-L001", 1, 7],
    "invalid_utf8_overlong" => ["LUMA-L001", 1, 3],
    "invalid_utf8_surrogate" => ["LUMA-L001", 2, 1],
    "invalid_utf8_after_multibyte" => ["LUMA-L001", 1, 2],
    "unterminated_eof" => ["LUMA-L003", 1, 5],
    "unterminated_newline" => ["LUMA-L003", 1, 5],
    "unterminated_cr" => ["LUMA-L003", 1, 5],
    "unterminated_interp_eof" => ["LUMA-L003", 1, 5],
    "unterminated_interp_newline" => ["LUMA-L003", 1, 5],
    "unterminated_nested" => ["LUMA-L003", 1, 5],
    "invalid_escape" => ["LUMA-L004", 1, 7],
    "invalid_escape_multibyte" => ["LUMA-L004", 1, 6],
    "escape_backslash_eof" => ["LUMA-L003", 1, 5],
    "escape_backslash_newline" => ["LUMA-L004", 1, 9],
    "bang_alone" => ["LUMA-L002", 1, 3],
    "ampersand_alone" => ["LUMA-L002", 1, 3],
    "open_brace" => ["LUMA-L002", 1, 3],
    "close_brace_outside" => ["LUMA-L002", 1, 3],
    "interpolation_unexpected" => ["LUMA-L002", 1, 6],
    "nul_byte" => ["LUMA-L002", 1, 2],
    "bom" => ["LUMA-L002", 1, 1]
  }.freeze
end
