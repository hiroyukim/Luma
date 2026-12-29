# frozen_string_literal: true

require "minitest/autorun" unless defined?(Minitest::Test)
require "term_screen_helpers"

# Issue #97 受け入れ条件「エスケープ列を解釈する最小の仮想スクリーン(テスト側)」の検査。根拠: ADR 0124。
class TermVirtualScreenTest < Minitest::Test
  include TermScreenHelpers

  def screen(bytes, rows: 4, cols: 10) = VirtualScreen.new(rows: rows, cols: cols).feed(bytes)

  def test_plain_text_and_newlines
    assert_equal ["ab", "cd", "", ""], screen("ab\r\ncd").lines
  end

  def test_lf_alone_keeps_the_column
    assert_equal ["ab", "  c", "", ""], screen("ab\nc").lines
  end

  def test_cursor_position_and_move
    s = screen("\e[2;3Hx\e[1Ay\e[2Dz")
    assert_equal ["  zy", "  x", "", ""], s.lines
    assert_equal [0, 3], [s.row, s.col]
  end

  def test_erase_in_display_and_line
    assert_equal ["", "", "", ""], screen("abc\r\ndef\e[2J").lines
    assert_equal ["ab", "", "", ""], screen("abcdef\e[3G\e[K").lines
    assert_equal ["   def", "", "", ""], screen("abcdef\e[3G\e[1K").lines
    assert_equal ["ab", "", "", ""], screen("ab\r\ncd\e[1A\e[2C\e[J").lines
  end

  def test_sgr_and_mode_switches_are_ignored_but_unknown_sequences_are_recorded
    s = screen("\e[1;31mhi\e[0m\e[?25l\e[5X")
    assert_equal "hi", s.text
    assert_equal ["\e[5X"], s.unknown
  end

  def test_scrolls_at_the_bottom_and_wraps_at_the_right_edge
    assert_equal %w[b c d], screen("a\nb\nc\nd", rows: 3).lines.map(&:strip)
    assert_equal %w[abcd ef], screen("abcdef", rows: 2, cols: 4).lines
  end

  def test_utf8_cells_and_truncated_escape
    assert_equal "あい", screen("あい").text
    assert_equal "a", screen("a\e[3").text
  end
end
