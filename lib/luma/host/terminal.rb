# frozen_string_literal: true

module Luma
  module Host
    # 端末(TTY)1本の制御の窓口(ADR 0107、ADR 0113)。`Host::Fds` が、`host_term_raw`・`host_term_size`・`host_poll` のために、
    # fd の IO ごとに持つ。IO は注入できる(`raw!`・`cooked!`・`winsize`・`tty?`・`wait_readable` を持つ偽IOでテストする。擬似端末は使わない)。
    #
    # `io/console`(Ruby 公式の標準拡張。default gem。docs/dependencies.md)は、このファイルの中だけで、実の IO を渡されたときに初めて読む。
    # 偽IOだけの実行や、端末を使わないプログラムでは、読み込まない。FFI・C拡張・gem は使わない。
    class Terminal
      # 端末でない(`tty?` が偽、または ioctl が ENOTTY)。Host::Fds が InvalidInput の値(`not a terminal`)へ変える。
      class NotATerminal < StandardError
        def initialize(message = "not a terminal") = super
      end

      def initialize(io:)
        @io = io
        @raw = false
        @saved = nil
        self.class.load_console if io.is_a?(::IO)
      end

      # `io/console` を読む。Ruby 標準の拡張で、`--disable-gems` でも読める(ADR 0115)。
      def self.load_console = require("io/console")

      def raw? = @raw

      def tty? = @io.respond_to?(:tty?) && @io.tty?

      # raw モード(エコー・行バッファ・シグナル文字の解釈を止める)にする。冪等: すでに raw なら何もせず、
      # 最初の呼出し前の状態の保存を保つ。TTY でなければ、IO に触れずに NotATerminal。
      def raw!
        return if @raw
        raise NotATerminal unless tty?

        @saved = @io.console_mode if @io.respond_to?(:console_mode)
        @io.raw!
        @raw = true
      rescue Errno::ENOTTY
        raise NotATerminal
      end

      # raw にする前の状態へ戻す。raw でなければ何もしない(TTY でなくても成功)。戻せなかった(IO が閉じているなど)ときは、
      # 例外を投げ、raw のままと記録する(安全網が再試行できる)。
      # 元の状態を保存できた IO は、その状態を書き戻す(`cooked!` は「標準の cooked」で、元の状態と同じとは限らない。ADR 0115)。
      def cooked!
        return unless @raw

        if @saved
          @io.console_mode = @saved
        else
          @io.cooked!
        end
        @raw = false
        @saved = nil
      end

      # [行, 列]。擬似端末などの [0, 0] は、そのまま返す(不明の扱いは Host::Fds が決める)。
      def winsize
        raise NotATerminal unless tty?

        @io.winsize
      rescue Errno::ENOTTY
        raise NotATerminal
      end

      # `IO#wait_readable` で、秒数まで待って、読めるなら true、時間切れなら false。EOF は読める(次の read が 0 を返す)。`wait_readable` を持たない IO
      # (偽の標準入力・通常のファイル)は、常に読める(POSIX の poll が通常ファイルを常に読めるとするのと同じ)。
      def readable_within?(seconds)
        return true unless @io.respond_to?(:wait_readable)

        !@io.wait_readable(seconds).nil?
      end
    end
  end
end
