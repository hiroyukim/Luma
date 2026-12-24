# frozen_string_literal: true

module Luma
  module MIR
    class Optimizer
      # 最適化ログの1件(設計書6節): pass名、関数、適用した規則、変更前後(表示用の文字列。削除ならafterはnil)、理由・前提。
      LogEntry = Data.define(:pass, :function, :rule, :before, :after, :reason)

      # 各passが使う、ログの書き込み口。変更前後の表示は MIR::Printer と同じ形式にそろえる。
      class Context
        def initialize(types:, function:, log:)
          @types = types
          @function = function
          @log = log
          @printer = Printer.new
        end

        # before・afterは命令または終端(またはnil)。
        def note(pass:, rule:, before:, after:, reason:)
          @log << LogEntry.new(pass: pass, function: @function.name, rule: rule, before: text(before),
                               after: text(after), reason: reason)
        end

        private

        def text(node) = node && @printer.describe(@types, @function, node)
      end

      # ログを `luma ir --opt` の表示にする。
      class LogPrinter
        def print(log)
          log.map { |entry| entry_lines(entry) }.join("\n")
        end

        private

        def entry_lines(entry)
          lines = ["[#{entry.pass}] #{entry.function} #{entry.rule}"]
          lines << "  before: #{entry.before}" if entry.before
          lines << "  after:  #{entry.after || '(removed)'}" if entry.before
          lines << "  reason: #{entry.reason}"
          lines.join("\n")
        end
      end
    end
  end
end
