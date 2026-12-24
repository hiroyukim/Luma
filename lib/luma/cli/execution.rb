# frozen_string_literal: true

module Luma
  class CLI
    # runとexecで共通の実行と結果表示。CLIが使う。
    module Execution
      private

      def finish_run(source, program, trace: false, gc_stress: false, gc_stats: false)
        result, heap = execute(program, trace, gc_stress)
        print_gc_stats(heap) if gc_stats
        return trap_exit(source, result.trap) if result.trapped?

        @stdout.puts(format_value(result.value))
        0
      end

      def execute(program, trace, gc_stress)
        vm = VM.new(trace: trace ? @stderr : nil, heap: Heap.new(stress: gc_stress))
        [vm.run(program), vm.heap]
      end

      def print_gc_stats(heap)
        @stderr.puts("gc: #{heap.stats}")
        heap.stats.cycles.each_with_index { |cycle, i| @stderr.puts("gc[#{i}]: #{cycle}") }
      end

      def format_value(value) = value.is_a?(Array) ? Builtins.show(value) : display_value(value)

      # 診断のSpanが指すファイル(requireで読み込んだものを含む)。分からなければ既定の入口ソース。
      def source_for(diagnostic, default)
        span = diagnostic.primary_span
        (span && @sources&.[](span.source_id)) || default
      end

      def display_value(value) = value == UNIT ? "()" : value.to_s

      def trap_exit(source, diagnostic)
        @stderr.puts(diagnostic_text(diagnostic, source_for(diagnostic, source)))
        1
      end
    end
  end
end
