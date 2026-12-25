# frozen_string_literal: true

require "minitest/autorun" unless defined?(Minitest::Test)
require "host_fd_helpers"

# Issue #58 受け入れ条件: Host::Fds の取り出し・標準入出力・台帳・引数の単体テスト。偽I/Oで固定する。
# 根拠: docs/spec/self_hosting.md 6節、ADR 0065 決定1・2、ADR 0020(Host::Resources)、ADR 0066。
class HostFdsStateTest < Minitest::Test
  include HostFdHelpers

  # --- 取り出し(6節: 1回だけ。対象が無いときは空: 暫定判断、ADR 0066) ---
  def test_error_message_is_taken_once_and_empty_when_nothing_is_pending
    fds, = new_fds
    assert_equal "", taken_message(fds), "nothing pending"
    open_op(fds, "/none", 0)
    first = taken_message(fds)
    refute_empty first
    assert_equal Encoding::UTF_8, first.encoding
    assert_equal "", taken_message(fds)
  end

  def test_bytes_empty_when_nothing_is_pending
    fds, = new_fds
    assert_equal "".b, taken_bytes(fds)
  end

  def test_a_new_fd_operation_discards_pending_values
    fds, = new_fds("/a" => "abc")
    fd = open_op(fds, "/a", 0)
    read_op(fds, fd, 3)
    write_op(fds, 1, "") # 別のfd操作
    assert_equal "".b, taken_bytes(fds)
    open_op(fds, "/none", 0)
    close_op(fds, fd)
    assert_equal "", taken_message(fds)
  end

  def test_a_success_does_not_leave_a_stale_error_message
    fds, = new_fds("/a" => "")
    open_op(fds, "/none", 0)
    open_op(fds, "/a", 0)
    assert_equal "", taken_message(fds)
  end

  # --- 標準入出力(0・1・2 はあらかじめ開いている) ---
  def test_fds_0_1_2_are_preopened_and_use_the_injected_io
    fds, _fs, out, err = new_fds({}, stdin: "in!")
    assert_equal 3, read_op(fds, 0, 10)
    assert_equal "in!".b, taken_bytes(fds)
    assert_equal 0, read_op(fds, 0, 10)
    assert_equal 2, write_op(fds, 1, "ok")
    assert_equal 3, write_op(fds, 2, "bad")
    assert_equal "ok", out.string
    assert_equal "bad", err.string
  end

  def test_standard_fds_have_one_direction_provisional
    fds, = new_fds
    assert_equal(-INVALID_INPUT, write_op(fds, 0, "x"))
    assert_equal(-INVALID_INPUT, read_op(fds, 1, 1))
    assert_equal(-INVALID_INPUT, read_op(fds, 2, 1))
  end

  def test_standard_fd_can_be_closed_once_without_closing_the_injected_io
    fds, _fs, out, = new_fds
    assert_equal 0, close_op(fds, 1)
    assert_equal(-CLOSED, write_op(fds, 1, "x"))
    assert_equal(-CLOSED, close_op(fds, 1))
    refute out.closed?
  end

  # --- 台帳(Host::Resources の再利用。閉じ忘れを検出できる) ---
  def test_ledger_detects_a_forgotten_close
    fds, = new_fds("/a" => "", "/b" => "")
    a = open_op(fds, "/a", 0)
    b = open_op(fds, "/b", 0)
    refute_equal a, b
    close_op(fds, a)
    assert_equal [b], fds.open_handles
    close_op(fds, b)
    assert_empty fds.open_handles
    assert_equal [a, b], fds.closed
  end

  def test_the_ledger_is_a_host_resources
    fds, = new_fds
    assert_kind_of Luma::Host::Resources, fds.ledger
    assert_empty fds.open_handles, "standard fds are not counted as leaks"
  end

  def test_failed_open_does_not_enter_the_ledger
    fds, = new_fds
    open_op(fds, "/none", 0)
    assert_empty fds.open_handles
  end

  # --- host_args(6節) ---
  def test_args_are_the_injected_strings_without_the_program_name
    fds, = new_fds({}, args: %w[a b あ])
    assert_equal %w[a b あ], fds.call(:HOST_ARGS, [])
    assert(fds.call(:HOST_ARGS, []).all?(&:frozen?))
    assert_equal [], new_fds[0].call(:HOST_ARGS, [])
  end

  def test_args_does_not_discard_a_pending_value
    fds, = new_fds("/a" => "z")
    fd = open_op(fds, "/a", 0)
    read_op(fds, fd, 1)
    fds.call(:HOST_ARGS, [])
    assert_equal "z".b, taken_bytes(fds)
  end

  # --- 失敗は例外にしない ---
  def test_failures_never_raise
    fds, = new_fds({}, denied: ["/s"])
    open_op(fds, "/s", 0)
    open_op(fds, "a\0b", 0)
    assert_equal(-INVALID_INPUT, open_op(fds, "a\0b", 0))
  end
end
