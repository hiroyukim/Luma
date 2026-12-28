# frozen_string_literal: true

require "minitest/autorun" unless defined?(Minitest::Test)
require "host_fd_helpers"
require "host_term_helpers"

# Issue #102 受け入れ条件: `host_term_raw(fd, on)`・`host_term_size(fd)`・`host_poll(fd, timeout_ms)` の Host 側(Host::Fds)。
# 根拠: ADR 0107 候補A の表・「非 TTY」・「終了処理」、ADR 0065 決定1(戻り値は Int、負が失敗で -r が種別コード)、ADR 0066、ADR 0113。
class HostTermFdsTest < Minitest::Test # rubocop:disable Metrics/ClassLength -- 仕様の項目ごとに1テスト(対応表)
  include HostFdHelpers
  include HostTermHelpers

  WARNING = "warning: terminal restored by host (raw mode was not closed)\n"

  def raw(fds, handle, flag) = fds.call(:TERM_RAW, [handle, flag])
  def size(fds, handle) = fds.call(:TERM_SIZE, [handle])
  def poll(fds, handle, millis) = fds.call(:POLL, [handle, millis])

  # --- host_term_raw ---
  def test_raw_on_and_off_succeed_and_pair_on_the_io
    tty = FakeTty.new
    fds, = tty_fds(tty)
    assert_equal 0, raw(fds, 0, 1)
    assert_predicate tty, :raw?
    assert_equal 0, raw(fds, 0, 0)
    refute_predicate tty, :raw?
    assert_equal %i[raw! cooked!], tty.log
  end

  def test_raw_on_is_idempotent_and_off_is_idempotent
    tty = FakeTty.new
    fds, = tty_fds(tty)
    assert_equal 0, raw(fds, 0, 0), "raw でないときの off は成功"
    assert_empty tty.log
    2.times { assert_equal 0, raw(fds, 0, 1) }
    assert_equal [:raw!], tty.log
    2.times { assert_equal 0, raw(fds, 0, 0) }
    assert_equal %i[raw! cooked!], tty.log
  end

  # 受け入れ条件(非 TTY): on=1 は InvalidInput(3)の値、メッセージ `not a terminal`。trap にしない。Host の状態は変わらない。
  def test_raw_on_a_non_terminal_is_invalid_input_with_the_message
    tty = FakeTty.new(tty: false)
    fds, = tty_fds(tty)
    assert_equal(-INVALID_INPUT, raw(fds, 0, 1))
    assert_equal "not a terminal", taken_message(fds)
    assert_equal "", taken_message(fds), "取り出すと空に戻る"
    assert_empty tty.log
    fds.restore_terminals
    assert_empty tty.log, "状態が変わっていないので、安全網も何もしない"
  end

  # 受け入れ条件: `host_term_raw(fd, 0)` は TTY でなくても成功。
  def test_raw_off_on_a_non_terminal_succeeds
    fds, = tty_fds(FakeTty.new(tty: false))
    assert_equal 0, raw(fds, 0, 0)
  end

  def test_raw_on_stdout_and_other_standard_fds_works_too
    tty = FakeTty.new
    fds = Luma::Host::Fds.new(stdin: StringIO.new, stdout: tty, stderr: StringIO.new)
    assert_equal 0, raw(fds, 1, 1)
    assert_predicate tty, :raw?
  end

  def test_raw_on_an_fd_that_is_not_open_is_closed
    fds, = tty_fds(FakeTty.new)
    assert_equal(-CLOSED, raw(fds, 9, 1))
    assert_equal "fd 9 is not open", taken_message(fds)
    assert_equal(-CLOSED, raw(fds, -1, 0))
  end

  def test_raw_flag_other_than_0_or_1_is_invalid_input
    tty = FakeTty.new
    fds, = tty_fds(tty)
    assert_equal(-INVALID_INPUT, raw(fds, 0, 2))
    assert_equal "invalid raw flag: 2", taken_message(fds)
    assert_equal(-INVALID_INPUT, raw(fds, 0, -1))
    assert_empty tty.log
  end

  # --- host_term_size ---
  def test_size_packs_rows_times_65536_plus_cols
    fds, = tty_fds(FakeTty.new(size: [24, 80]))
    assert_equal((24 * 65_536) + 80, size(fds, 0))
    assert_equal 1_572_944, size(fds, 0)
  end

  def test_size_limits_are_one_to_max
    fds, = tty_fds(FakeTty.new(size: [1, 1]))
    assert_equal 65_537, size(fds, 0)
    big, = tty_fds(FakeTty.new(size: [70_000, 65_535]))
    assert_equal((65_535 * 65_536) + 65_535, size(big, 0), "行は 65535 に切り詰める")
  end

  # 擬似端末などで ioctl が 0 を返したら 0(不明)。Luma 側が既定の 24×80 にする。
  def test_unknown_size_is_zero_when_rows_or_cols_is_zero
    [[0, 0], [0, 80], [24, 0]].each do |rows_cols|
      fds, = tty_fds(FakeTty.new(size: rows_cols))
      assert_equal 0, size(fds, 0), rows_cols.inspect
    end
  end

  def test_size_of_a_non_terminal_is_invalid_input_not_a_terminal
    fds, = tty_fds(FakeTty.new(tty: false))
    assert_equal(-INVALID_INPUT, size(fds, 0))
    assert_equal "not a terminal", taken_message(fds)
  end

  def test_size_of_an_fd_that_is_not_open_is_closed
    fds, = tty_fds(FakeTty.new)
    assert_equal(-CLOSED, size(fds, 4))
  end

  # --- host_poll ---
  def test_poll_returns_1_when_readable_and_0_on_timeout_and_passes_the_milliseconds
    tty = FakeTty.new(readable: true)
    fds, = tty_fds(tty)
    assert_equal 1, poll(fds, 0, 50)
    tty.readable = false
    assert_equal 0, poll(fds, 0, 0)
    assert_equal [0.05, 0.0], tty.timeouts
  end

  # 時間切れと EOF を区別する(EOF は 1。次の host_read が 0 を返す)。実のパイプで確かめる。
  def test_poll_distinguishes_timeout_and_eof_on_a_real_pipe
    reader, writer = IO.pipe
    fds = Luma::Host::Fds.new(stdin: reader, stdout: StringIO.new, stderr: StringIO.new)
    assert_equal 0, poll(fds, 0, 1), "データも EOF も無い"
    writer.close
    assert_equal 1, poll(fds, 0, 1), "EOF"
    assert_equal 0, read_op(fds, 0, 8), "次の host_read は EOF の 0"
  ensure
    [reader, writer].each { |io| io.close unless io.closed? }
  end

  def test_poll_on_a_non_terminal_stdin_works
    fds, = new_fds({}, stdin: "abc")
    assert_equal 1, poll(fds, 0, 0)
  end

  def test_poll_negative_timeout_is_invalid_input
    fds, = tty_fds(FakeTty.new)
    assert_equal(-INVALID_INPUT, poll(fds, 0, -1))
    assert_equal "timeout must not be negative, got -1", taken_message(fds)
  end

  def test_poll_on_closed_or_write_only_fd
    fds, = tty_fds(FakeTty.new)
    assert_equal(-CLOSED, poll(fds, 7, 0))
    assert_equal(-INVALID_INPUT, poll(fds, 1, 0), "標準出力は読めない")
    assert_equal "fd 1 is not open for reading", taken_message(fds)
  end

  def test_poll_huge_timeout_is_limited_not_a_failure
    tty = FakeTty.new(readable: true)
    fds, = tty_fds(tty)
    assert_equal 1, poll(fds, 0, 10**30)
    assert_equal [3600.0], tty.timeouts
  end

  # --- 保留中の値(ADR 0066 暫定判断2) ---
  def test_a_new_operation_discards_the_pending_message
    fds, = tty_fds(FakeTty.new(tty: false, readable: true))
    assert_equal(-INVALID_INPUT, raw(fds, 0, 1))
    assert_equal 1, poll(fds, 0, 0)
    assert_equal "", taken_message(fds), "成功した操作の後に、古い失敗メッセージは残らない"
  end

  # --- 安全網(Host の終了処理) ---
  def test_restore_terminals_restores_a_raw_terminal_and_warns_once
    tty = FakeTty.new
    fds, _out, err = tty_fds(tty)
    raw(fds, 0, 1)
    assert_equal 1, fds.restore_terminals
    refute_predicate tty, :raw?
    assert_equal WARNING, err.string
    assert_equal 0, fds.restore_terminals, "2回目は何もしない"
    assert_equal WARNING, err.string
  end

  def test_restore_terminals_is_silent_when_the_pair_was_closed
    tty = FakeTty.new
    fds, _out, err = tty_fds(tty)
    raw(fds, 0, 1)
    raw(fds, 0, 0)
    assert_equal 0, fds.restore_terminals
    assert_equal "", err.string
  end

  def test_restore_terminals_reports_a_failure_and_keeps_going
    tty = FakeTty.new
    fds, _out, err = tty_fds(tty)
    raw(fds, 0, 1)
    def tty.cooked! = raise(IOError, "gone")
    assert_equal 0, fds.restore_terminals
    assert_equal "warning: could not restore terminal: IOError\n", err.string
  end

  # raw のまま host_close した fd(Host が開いたもの)は、閉じる前に戻す(閉じた IO は戻せない)。
  def test_closing_a_raw_fd_restores_it_first
    tty = FakeTty.new
    fs = Object.new
    fs.define_singleton_method(:open) { |_path, _mode| tty }
    err = StringIO.new
    fds = Luma::Host::Fds.new(stdin: StringIO.new, stdout: StringIO.new, stderr: err, file_system: fs)
    fd = fds.call(:FD_OPEN, ["/dev/fake-tty", 0])
    raw(fds, fd, 1)
    assert_equal 0, close_op(fds, fd)
    refute_predicate tty, :raw?
    assert_equal WARNING, err.string
    assert_equal 0, fds.restore_terminals
  end
end
