# frozen_string_literal: true

require "minitest/autorun" unless defined?(Minitest::Test)
require "test_helper"

class SourceTest < Minitest::Test
  include LumaTestHelper

  def test_line_and_column_are_one_based
    s = source("ab\ncd")
    assert_equal [1, 1], s.location(0).to_a
    assert_equal [2, 1], s.location(3).to_a
    assert_equal [2, 3], s.location(5).to_a
  end

  def test_column_counts_unicode_scalars_not_bytes
    s = source("# 日本語\n1")
    # "# 日本語" は 2 + 9 = 11 バイト、改行の位置は列6
    assert_equal [1, 6], s.location(11).to_a
    assert_equal [2, 1], s.location(12).to_a
  end

  def test_crlf_keeps_cr_on_previous_line
    s = source("1\r\n2")
    assert_equal [0, 3], s.line_starts
    assert_equal [1, 2], s.location(1).to_a
  end

  def test_out_of_range_offset_is_rejected
    assert_raises(ArgumentError) { source("a").location(2) }
  end

  def test_span_is_half_open
    s = source("12 + 3")
    span = Luma::Span.new(source_id: 0, start_byte: 0, end_byte: 2)
    assert_equal "12", s.slice(span)
    assert_equal 2, span.length
  end
end
