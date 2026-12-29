# frozen_string_literal: true

require "stringio"

# Issue #102(端末制御の Host ABI)のテストで共有する偽の端末。実端末・擬似端末(PTY)・実の標準入出力に触れない。
# 根拠: ADR 0107(`Host::Terminal.new(io:)` に `raw!`・`cooked!`・`winsize`・`tty?`・`wait_readable` を持つ偽 IO を注入する)。
module HostTermHelpers
  # 偽の端末。`log` が呼ばれた操作の順を残す。非 TTY(tty: false)の `raw!`・`winsize` は、実の IO と同じく
  # Errno::ENOTTY を投げる(Host::Terminal が先に tty? で止めるので、投げられないのが正しい)。
  class FakeTty
    attr_reader :log, :timeouts, :written
    attr_accessor :size, :readable, :tty

    def initialize(tty: true, size: [24, 80], readable: false, input: "")
      @tty = tty
      @size = size
      @readable = readable # wait_readable が返すもの(true=読める、false=時間切れ)
      @input = input.b
      @state = :cooked
      @log = []
      @timeouts = []
      @written = +"".b
    end

    def tty? = @tty
    def raw? = @state == :raw

    def raw!
      @log << :raw!
      raise Errno::ENOTTY unless @tty

      @state = :raw
    end

    def cooked!
      @log << :cooked!
      @state = :cooked
    end

    def winsize
      @log << :winsize
      raise Errno::ENOTTY unless @tty

      @size
    end

    def wait_readable(seconds = nil)
      @log << :wait_readable
      @timeouts << seconds
      @readable ? self : nil
    end

    def readpartial(max)
      raise EOFError, "end of file reached" if @input.empty?

      @input.slice!(0, max)
    end

    def write(bytes)
      @written << bytes.b
      bytes.bytesize
    end

    def flush = self
    def close = nil
  end

  # `console_mode` / `console_mode=`(io/console の、端末の状態の保存と書戻し)も持つ偽の端末。raw! で状態が変わり、
  # 書戻しで元の状態になる。cooked! は「元の状態」とは別の標準の状態にする(実際の cooked! と同じ。ADR 0115)。
  class FakeTtyWithMode < FakeTty
    attr_reader :mode

    def initialize(**)
      super
      @mode = :original
    end

    def console_mode
      @log << :console_mode
      @mode
    end

    def console_mode=(value)
      @log << [:console_mode=, value]
      @mode = value
    end

    def raw!
      super
      @mode = :raw
    end

    def cooked!
      super
      @mode = :standard_cooked
    end
  end

  # 書込みで例外を投げる偽の標準出力(Host の例外の経路の検査)。
  class ExplodingOut
    def write(_bytes) = raise(IOError, "host exploded")
    def flush = self
  end

  def tty_fds(tty, **)
    out = StringIO.new
    err = StringIO.new
    [Luma::Host::Fds.new(stdin: tty, stdout: out, stderr: err, file_system: Luma::Host::FileSystem.new, **), out, err]
  end
end
