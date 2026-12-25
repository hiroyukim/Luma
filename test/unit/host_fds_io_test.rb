# frozen_string_literal: true

require "minitest/autorun" unless defined?(Minitest::Test)
require "host_fd_helpers"

# Issue #58 受け入れ条件: Host::Fds の read・write の単体テスト(部分read/write、EOF、max<=0、進捗0)。偽I/Oで固定する。
# 根拠: docs/spec/self_hosting.md 6節、ADR 0065 決定1・2、ADR 0066。
class HostFdsIoTest < Minitest::Test
  include HostFdHelpers

  # --- host_read(6節: 0はEOF、max<=0はInvalidInput、部分read、バイト列は取り出し) ---
  def test_read_returns_count_and_the_bytes_are_taken_exactly_once
    fds, = new_fds("/a" => "hello")
    fd = open_op(fds, "/a", 0)
    assert_equal 5, read_op(fds, fd, 100)
    assert_equal "hello".b, taken_bytes(fds)
    assert_equal Encoding::BINARY, taken_bytes(fds).encoding
    assert_equal "".b, taken_bytes(fds), "second take is empty (provisional, ADR 0066)"
  end

  def test_read_zero_is_eof_and_the_taken_bytes_are_empty
    fds, = new_fds("/a" => "")
    fd = open_op(fds, "/a", 0)
    assert_equal 0, read_op(fds, fd, 8)
    assert_equal "".b, taken_bytes(fds)
  end

  def test_partial_reads_return_fewer_bytes_than_requested
    fds, = new_fds({ "/a" => "abcdefg" }, read_chunk: 3)
    fd = open_op(fds, "/a", 0)
    got = []
    while (n = read_op(fds, fd, 10)).positive?
      got << [n, taken_bytes(fds)]
    end
    assert_equal [[3, "abc".b], [3, "def".b], [1, "g".b]], got
    assert_equal 0, n
  end

  def test_read_with_nonpositive_max_is_invalid_input_and_does_not_consume
    fds, = new_fds("/a" => "xy")
    fd = open_op(fds, "/a", 0)
    [0, -1, -100].each do |max|
      assert_equal(-INVALID_INPUT, read_op(fds, fd, max), max)
      refute_empty taken_message(fds)
    end
    assert_equal 2, read_op(fds, fd, 2)
  end

  def test_read_with_a_huge_max_is_a_partial_read_not_a_failure
    fds, = new_fds("/a" => "abc")
    fd = open_op(fds, "/a", 0)
    assert_equal 3, read_op(fds, fd, 10**30)
  end

  def test_read_of_a_write_only_fd_is_invalid_input
    fds, = new_fds("/a" => "")
    fd = open_op(fds, "/a", 1)
    assert_equal(-INVALID_INPUT, read_op(fds, fd, 1))
  end

  # --- host_write(6節: 部分書込み 0〜長さ。進捗0もHostは返すだけ) ---
  def test_write_returns_the_written_count_including_partial_and_zero
    fds, fs, = new_fds({ "/a" => "" }, write_chunk: 2)
    fd = open_op(fds, "/a", 1)
    assert_equal 2, write_op(fds, fd, "abcd")
    assert_equal "ab".b, fs.files["/a"]
    assert_equal 0, write_op(fds, fd, "")
    fds0, = new_fds({ "/a" => "" }, write_chunk: 0)
    fd0 = open_op(fds0, "/a", 1)
    assert_equal 0, write_op(fds0, fd0, "abc"), "zero progress is returned as is"
  end

  def test_write_to_a_read_only_fd_is_invalid_input
    fds, = new_fds("/a" => "x")
    fd = open_op(fds, "/a", 0)
    assert_equal(-INVALID_INPUT, write_op(fds, fd, "y"))
  end
end
