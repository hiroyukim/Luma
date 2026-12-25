# frozen_string_literal: true

module Luma
  class VM
    # traceの行の整形。結果には影響しない。VMが使う。
    module Tracing
      private

      # record_history: true のときだけ、値スタックの写しを残す(ADR 0053)。
      def record_history_entry
        @history << @stack.map { |v| @heap.materialize(v) }.freeze if @record_history
      end

      # 例: "0000 CONST 0  => [1]"。命令の実行後の値スタックを示す。関数を持つプログラムでは、
      # 実行したフレームと(CALLでは)呼出し先を足す。
      def trace_line(program, index, ins, frame)
        return unless @trace

        line = format("%04d %-10s => [%s]", index, ins, @stack.map { |v| trace_value(v) }.join(", "))
        unless program.functions.empty?
          line += "  @#{frame.function ? frame.function.name : '<entry>'} depth=#{@frames.length - 1}"
          line += " -> #{program.functions[ins.operand[0]].name}" if ins.opcode == :CALL
        end
        @trace.puts(line)
      end

      # 配列は `[1, 2]` の形で出す(Array#joinは入れ子を平らにしてしまうため)。
      def trace_value(value)
        materialized = @heap.materialize(value)
        materialized.is_a?(Array) ? Builtins.show(materialized) : materialized
      end
    end
  end
end
