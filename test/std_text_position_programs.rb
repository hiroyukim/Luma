# frozen_string_literal: true

require "std_bytes_text_programs"

# Issue #54 の line_column・parse_int のプログラム集(ADR 0057 決定2、ADR 0063)。
module StdTextPositionPrograms
  P = StdBytesTextPrograms

  def self.lc(str, offset) = P.main("lc(#{P.utf8(str)}, #{offset})")

  # 決定2: バイト位置 -> (行, 列)。1始まり、列はUnicodeスカラー値単位。値は line*1000+column、None は -1。
  POSITION = {
    "start of text is 1:1" => [lc("abc", 0), 1001],
    "middle of the first line" => [lc("abc", 2), 1003],
    "end of text (half-open interval)" => [lc("abc", 3), 1004],
    "empty text at 0" => [P.main("lc(empty(), 0)"), 1001],
    "after LF starts a new line" => [lc("a\nb", 2), 2001],
    "end of an LF-terminated text" => [lc("a\n", 2), 2001],
    "LF itself is on the previous line" => [lc("a\nb", 1), 1002],
    "blank lines" => [lc("\n\nx", 2), 3001],
    "CR is part of the previous line, LF starts the next" => [lc("a\r\nb", 3), 2001],
    "CR column counts" => [lc("a\r\nb", 2), 1003],
    "column counts scalars, not bytes (2-byte)" => [lc("éx", 2), 1002],
    "column counts scalars, not bytes (3-byte)" => [lc("あいx", 6), 1003],
    "column counts scalars, not bytes (4-byte)" => [lc("😀x", 4), 1002],
    "multibyte on the second line" => [lc("ab\nあいう", 9), 2003],
    "mid-scalar offset is rejected" => [lc("あ", 1), -1],
    "mid-scalar offset 2 is rejected" => [lc("あ", 2), -1],
    "offset beyond the length is rejected" => [lc("abc", 4), -1],
    "negative offset is rejected" => [lc("abc", -1), -1],
    "invalid UTF-8 before the offset is rejected" => [P.main("lc(#{P.bytes(0xFF, 0x61)}, 2)"), -1],
    "invalid UTF-8 after the offset does not matter" => [P.main("lc(#{P.bytes(0x61, 0xFF)}, 1)"), 1002]
  }.freeze

  BIG = "123456789012345678901234567890"

  def self.pi(text) = P.main("oi(Std::Text.parse_int(#{text.inspect}))")

  # 決定2: parse_int(桁を Int で畳み込む)。None は -1。
  PARSE_INT = {
    "zero" => [pi("0"), 0],
    "digits" => [pi("12345"), 12_345],
    "leading zeros" => [pi("007"), 7],
    "negative" => [P.main('0 - oi(Std::Text.parse_int("-45"))'), 45],
    "empty is rejected" => [pi(""), -1],
    "lone minus is rejected" => [pi("-"), -1],
    "trailing garbage is rejected" => [pi("12a"), -1],
    "leading space is rejected" => [pi(" 1"), -1],
    "plus sign is rejected" => [pi("+1"), -1],
    "non-ASCII digit is rejected" => [pi("１"), -1],
    "arbitrary precision (no overflow)" => [
      P.main("if oi(Std::Text.parse_int(\"#{BIG}\")) == #{BIG}\n  1\nelse\n  0\nend"), 1
    ],
    "minus zero" => [P.main('oi(Std::Text.parse_int("-0"))'), 0]
  }.freeze
end
