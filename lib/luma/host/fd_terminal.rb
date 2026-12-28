# frozen_string_literal: true

require_relative "terminal"

module Luma
  module Host
    # `host_term_raw`・`host_term_size`・`host_poll` の Host 側(ADR 0107、ADR 0113)。Host::Fds が取り込み、fd の台帳(@entries)・
    # 失敗の値(`failure`)・保留中の値(`clear_pending`)を共有する。端末は fd ごとの Host::Terminal で、実の IO を使うときだけ
    # `io/console` を読む(terminal.rb)。
    module FdTerminal
      # `host_poll` の待ちの上限(ミリ秒)。巨大な値で Ruby の待ちが壊れないようにする(ADR 0113)。
      MAX_POLL_MS = 3_600_000
      # `host_term_size` の行・列の上限(1つの Int へ 65536 倍して詰めるため。ADR 0107)。
      MAX_TERM_DIMENSION = 65_535
      RESTORE_WARNING = "warning: terminal restored by host (raw mode was not closed)\n"

      # Host の終了処理(安全網。ADR 0107「終了処理」2・3)。raw のままの端末を戻し、警告を stderr に出す。戻した数を返す。
      # `defer` が戻していれば何もしない。`host_exit`・trap・Host の例外の経路でも、呼出し側(CLI)の ensure から呼ぶ。
      def restore_terminals
        @terminals.values.count { |terminal| restore(terminal) }
      end

      private

      def terminal_call(opcode, args)
        case opcode
        when :TERM_RAW then term_raw(*args)
        when :TERM_SIZE then term_size(*args)
        when :POLL then poll(*args)
        else raise ArgumentError, "unknown fd opcode: #{opcode}"
        end
      end

      # `on=1` は raw、`on=0` は開始前の状態へ戻す(どちらも冪等)。TTY でない fd の `on=1` は InvalidInput(`not a terminal`)の値。
      # `on=0` は TTY でなくても成功(後始末の呼出しが失敗しない)。fd の向きは問わない(標準出力の端末にも使える)。
      def term_raw(handle, flag)
        clear_pending
        return failure(:invalid_input, "invalid raw flag: #{flag}") unless [0, 1].include?(flag)

        entry = @entries[handle]
        return failure(:closed, "fd #{handle} is not open") unless entry

        terminal = terminal_for(handle, entry)
        flag == 1 ? terminal.raw! : terminal.cooked!
        0
      rescue Terminal::NotATerminal => e
        failure(:invalid_input, e.message)
      rescue SystemCallError, IOError => e
        failure(:other, "cannot change terminal mode of fd #{handle}: #{system_message(e)}")
      end

      # 行 × 65536 + 列。行・列のどちらかが 0(擬似端末など)なら 0(不明。Luma 側が既定にする)。
      def term_size(handle)
        clear_pending
        entry = @entries[handle]
        return failure(:closed, "fd #{handle} is not open") unless entry

        rows, cols = terminal_for(handle, entry).winsize
        return 0 if rows.to_i <= 0 || cols.to_i <= 0

        (rows.clamp(1, MAX_TERM_DIMENSION) * 65_536) + cols.clamp(1, MAX_TERM_DIMENSION)
      rescue Terminal::NotATerminal => e
        failure(:invalid_input, e.message)
      rescue SystemCallError, IOError => e
        failure(:other, "cannot get terminal size of fd #{handle}: #{system_message(e)}")
      end

      # 1=読める(EOF を含む)、0=時間切れ。読める fd だけ(向きの違いは InvalidInput)。
      def poll(handle, timeout_ms)
        clear_pending
        entry = entry_for(handle, :read)
        return entry if entry.is_a?(Integer)
        return failure(:invalid_input, "timeout must not be negative, got #{timeout_ms}") if timeout_ms.negative?

        seconds = [timeout_ms, MAX_POLL_MS].min / 1000.0
        terminal_for(handle, entry).readable_within?(seconds) ? 1 : 0
      rescue SystemCallError, IOError => e
        failure(:other, "cannot poll fd #{handle}: #{system_message(e)}")
      end

      def terminal_for(handle, entry) = (@terminals[handle] ||= Terminal.new(io: entry.io))

      def restore_terminal_of(handle)
        terminal = @terminals.delete(handle)
        restore(terminal) if terminal
      end

      # raw のままなら戻して警告を出す(戻したら true)。戻せなければ、その旨を警告して false(例外にしない: 終了処理の途中なので)。
      def restore(terminal)
        return false unless terminal.raw?

        terminal.cooked!
        warn_host(RESTORE_WARNING)
        true
      rescue SystemCallError, IOError => e
        warn_host("warning: could not restore terminal: #{system_message(e)}\n")
        false
      end

      def warn_host(text)
        @stderr.write(text)
        @stderr.flush if @stderr.respond_to?(:flush)
      end
    end
  end
end
