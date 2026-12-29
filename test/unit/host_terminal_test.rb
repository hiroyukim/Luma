# frozen_string_literal: true

require "minitest/autorun" unless defined?(Minitest::Test)
require "test_helper"
require "host_term_helpers"

# Issue #102 受け入れ条件: `Luma::Host::Terminal.new(io:)`(`raw!`・`cooked!`・`winsize`・`tty?`・`wait_readable`)。
# 根拠: ADR 0107「候補の比較」(テスト容易性・非 TTY の動作)・「終了処理」、ADR 0113(暫定判断)・0115(状態の書戻し)。
class HostTerminalTest < Minitest::Test # rubocop:disable Metrics/ClassLength -- 仕様の項目ごとに1テスト(対応表)
  include HostTermHelpers

  Terminal = Luma::Host::Terminal

  def terminal(io) = Terminal.new(io: io)

  # --- 状態遷移(ADR 0107 の偽IOが記録する(1)) ---
  def test_raw_then_cooked_is_a_pair
    io = FakeTty.new
    t = terminal(io)
    refute_predicate t, :raw?
    t.raw!
    assert_predicate t, :raw?
    assert_predicate io, :raw?
    t.cooked!
    refute_predicate t, :raw?
    refute_predicate io, :raw?
    assert_equal %i[raw! cooked!], io.log
  end

  # 規則: `on=1` の2重呼出しは、1回目の保存を保つ(冪等)。
  def test_raw_twice_touches_the_io_once
    io = FakeTty.new
    t = terminal(io)
    t.raw!
    t.raw!
    assert_equal [:raw!], io.log
    t.cooked!
    assert_equal %i[raw! cooked!], io.log
  end

  # 規則: `on=0` は raw でないときも成功(冪等)で、IO に触れない。
  def test_cooked_without_raw_is_a_noop
    io = FakeTty.new
    t = terminal(io)
    t.cooked!
    t.cooked!
    assert_empty io.log
    t.raw!
    t.cooked!
    t.cooked!
    assert_equal %i[raw! cooked!], io.log
  end

  def test_can_go_raw_again_after_cooked
    io = FakeTty.new
    t = terminal(io)
    2.times do
      t.raw!
      t.cooked!
    end
    assert_equal %i[raw! cooked! raw! cooked!], io.log
  end

  # 規則(ADR 0107「開始前の状態へ戻す」、ADR 0115): console_mode を持つ IO では、raw! の前の状態を保存し、書き戻す。
  # 2重呼出しでも、保存は1回目の(元の)状態。
  def test_original_mode_is_saved_once_and_written_back
    io = FakeTtyWithMode.new
    t = terminal(io)
    t.raw!
    t.raw!
    assert_equal :raw, io.mode
    t.cooked!
    assert_equal :original, io.mode
    assert_equal [:console_mode, :raw!, [:console_mode=, :original]], io.log # rubocop:disable Style/SymbolArray -- 入れ子の配列を含む
  end

  # console_mode を持たない IO(偽IO)では、cooked! に頼る。
  def test_without_console_mode_falls_back_to_cooked
    io = FakeTty.new
    t = terminal(io)
    t.raw!
    t.cooked!
    assert_equal %i[raw! cooked!], io.log
  end

  # --- 非 TTY(ADR 0107「非 TTY のときの動作」) ---
  def test_not_a_terminal_for_raw_and_winsize_and_the_io_is_untouched
    io = FakeTty.new(tty: false)
    t = terminal(io)
    refute_predicate t, :tty?
    assert_raises(Terminal::NotATerminal) { t.raw! }
    assert_raises(Terminal::NotATerminal) { t.winsize }
    refute_predicate t, :raw?
    assert_empty io.log, "tty? で止まり、raw!・winsize は呼ばれない"
  end

  def test_enotty_from_the_io_is_not_a_terminal_too
    io = FakeTty.new
    # tty? が真でも ioctl が ENOTTY(擬似端末の一部)
    def io.tty? = true
    def io.raw! = raise(Errno::ENOTTY)
    t = terminal(io)
    assert_raises(Terminal::NotATerminal) { t.raw! }
    refute_predicate t, :raw?
  end

  def test_a_failed_cooked_keeps_the_raw_state_so_the_safety_net_can_retry
    io = FakeTty.new
    t = terminal(io)
    t.raw!
    def io.cooked! = raise(IOError, "closed")
    assert_raises(IOError) { t.cooked! }
    assert_predicate t, :raw?
  end

  # --- サイズ ---
  def test_winsize_returns_rows_and_cols
    assert_equal [30, 100], terminal(FakeTty.new(size: [30, 100])).winsize
  end

  # 擬似端末などの [0, 0] は「不明」。Terminal は値をそのまま返し、不明の扱いは Host::Fds が決める。
  def test_winsize_zero_is_passed_through
    assert_equal [0, 0], terminal(FakeTty.new(size: [0, 0])).winsize
  end

  # --- 入力待ち(ADR 0107 host_poll) ---
  def test_readable_within_true_when_the_io_is_readable_and_false_on_timeout
    io = FakeTty.new(readable: true)
    t = terminal(io)
    assert t.readable_within?(0.05)
    io.readable = false
    refute t.readable_within?(0.05)
    assert_equal [0.05, 0.05], io.timeouts
  end

  # wait_readable を持たない IO(偽の標準入力・ファイル)は、常に読める(POSIX の poll の通常ファイルと同じ)。
  def test_io_without_wait_readable_is_always_readable
    assert terminal(StringIO.new("abc")).readable_within?(0)
  end

  # 実の IO(パイプ)で、時間切れと EOF を区別する(EOF は読める扱い)。
  def test_real_pipe_distinguishes_timeout_and_eof
    reader, writer = IO.pipe
    t = terminal(reader)
    refute t.readable_within?(0), "データも EOF も無い: 時間切れ"
    writer.write("x")
    assert t.readable_within?(0)
    reader.readpartial(10)
    refute t.readable_within?(0)
    writer.close
    assert t.readable_within?(0), "EOF は読める(次の read が 0 を返す)"
  ensure
    [reader, writer].each { |io| io.close unless io.closed? }
  end

  # --- 構成の制約(ADR 0107「Ruby 標準 API への対応」) ---
  def test_io_console_is_required_only_in_terminal_rb
    root = LumaTestHelper::ROOT
    files = Dir.glob(File.join(root, "{lib,bin,compiler,stdlib}/**/*")).select { |f| File.file?(f) }
    hits = files.select { |f| File.read(f, encoding: Encoding::UTF_8).match?(%r{require\s*\(?\s*["']io/console}) }
    assert_equal [File.join(root, "lib/luma/host/terminal.rb")], hits
  end
end
