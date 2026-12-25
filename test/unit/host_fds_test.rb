# frozen_string_literal: true

require "minitest/autorun" unless defined?(Minitest::Test)
require "host_fd_helpers"

# Issue #58 受け入れ条件: Host::Fds(fd操作・取り出し・台帳)の単体テスト。偽I/Oで固定する。
# 根拠: docs/spec/self_hosting.md 6節、ADR 0065 決定1・2、ADR 0056・0060(IoKindの順序)、ADR 0020(Host::Resources)、ADR 0066。
class HostFdsTest < Minitest::Test
  include HostFdHelpers

  # --- 種別コード(6節: IoKind の順序に揃える。Hostが返すのは 1・2・3・7・8) ---
  def test_kind_codes_follow_the_iokind_order
    assert_equal({ not_found: 1, permission_denied: 2, invalid_input: 3, closed: 7, other: 8 },
                 Luma::Host::Fds::KIND_CODES.slice(:not_found, :permission_denied, :invalid_input, :closed, :other))
  end

  # --- host_open(6節: mode 0=読み、1=書き(作成して切詰め)、2=追記) ---
  def test_open_read_returns_a_fd_of_3_or_more_and_close_returns_zero
    fds, = new_fds("/a" => "hi")
    fd = open_op(fds, "/a", 0)
    assert_operator fd, :>=, 3
    assert_equal 0, close_op(fds, fd)
  end

  def test_open_write_creates_and_truncates_and_append_keeps
    fds, fs, = new_fds("/a" => "old")
    fd = open_op(fds, "/a", 1)
    write_op(fds, fd, "new")
    close_op(fds, fd)
    assert_equal "new".b, fs.files["/a"]
    fd = open_op(fds, "/a", 2)
    write_op(fds, fd, "+more")
    close_op(fds, fd)
    assert_equal "new+more".b, fs.files["/a"]
    fd = open_op(fds, "/created", 1)
    close_op(fds, fd)
    assert_equal "".b, fs.files["/created"]
  end

  def test_open_failures_are_negative_kind_codes_with_a_message
    fds, = new_fds({ "/x" => "" }, denied: ["/secret"], directories: ["/dir"])
    assert_equal(-NOT_FOUND, open_op(fds, "/none", 0))
    assert_includes taken_message(fds), "/none"
    assert_equal(-PERMISSION_DENIED, open_op(fds, "/secret", 0))
    assert_equal(-INVALID_INPUT, open_op(fds, "/dir", 0))
    assert_equal(-OTHER, open_op(fds, "/io-error", 1))
  end

  def test_open_with_an_unknown_mode_is_invalid_input
    fds, = new_fds("/a" => "")
    [-1, 3, 99].each do |mode|
      assert_equal(-INVALID_INPUT, open_op(fds, "/a", mode), mode)
      refute_empty taken_message(fds)
    end
  end

  # --- host_close(6節: 閉じたfdの再close・閉じたfdへのread/writeは Closed) ---
  def test_closed_fd_operations_are_closed_errors
    fds, = new_fds("/a" => "x")
    fd = open_op(fds, "/a", 0)
    assert_equal 0, close_op(fds, fd)
    assert_equal(-CLOSED, close_op(fds, fd))
    assert_equal(-CLOSED, read_op(fds, fd, 1))
    assert_equal(-CLOSED, write_op(fds, fd, "y"))
    refute_empty taken_message(fds)
  end

  def test_a_never_opened_fd_is_closed_provisional
    fds, = new_fds
    [3, 99, -5].each do |fd|
      assert_equal(-CLOSED, read_op(fds, fd, 1), fd)
      assert_equal(-CLOSED, write_op(fds, fd, "y"), fd)
      assert_equal(-CLOSED, close_op(fds, fd), fd)
    end
  end

  def test_close_really_closes_the_underlying_io
    fds, fs, = new_fds("/a" => "x")
    fd = open_op(fds, "/a", 0)
    close_op(fds, fd)
    assert_empty fs.unclosed
  end
end
