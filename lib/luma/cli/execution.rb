# frozen_string_literal: true

module Luma
  class CLI
    # runとexecで共通の実行と結果表示。CLIが使う。
    module Execution
      private

      # `--` の後ろをプログラムの引数にする(`host_args` の値、ADR 0067)。`--` の後ろは、`--` や `-` で始まる値も含めて
      # CLIのオプションとして解釈しない。UTF-8として不正な引数は LUMA-C001 で拒否する(終了コード2)。
      # オプションの解析より先に呼ぶこと。成功なら nil、拒否したら終了コードを返す。
      def take_program_args
        index = @argv.index("--")
        return nil unless index

        args = @argv.slice!(index..).drop(1).map { |arg| arg.dup.force_encoding(Encoding::UTF_8) }
        bad = args.index { |arg| !arg.valid_encoding? }
        return reject_program_arg(bad) if bad

        @program_args = args.map(&:freeze)
        nil
      end

      def reject_program_arg(index)
        diagnostic = Diagnostic.new(code: "LUMA-C001", primary_span: nil,
                                    message: "argument #{index + 1} after '--' is not valid UTF-8")
        @stderr.puts(diagnostic.format(nil))
        2
      end

      def finish_run(source, program, trace: false, gc_stress: false, gc_stats: false)
        Host::Jit.activate # 実行の直前。コンパイル・読込みの短い処理には使わない(Issue #90、ADR 0125)
        result, heap = execute(program, trace, gc_stress)
        print_gc_stats(heap) if gc_stats
        return trap_exit(source, result.trap) if result.trapped?
        return result.exit_code if result.exited? # `host_exit`(ADR 0073)。値もerror行も出さない

        report_value(result.value, main_return_type(program))
      end

      # `main` の戻り型で報告を分ける(ADR 0025、設計書104行)。Int・式はそのまま表示、Unit・Okは何も表示せず終了0、
      # Errは `error: メッセージ` をstderrへ出して終了1。戻り型は.lbcにも残っているので、exec も同じ。
      def report_value(value, return_type)
        case return_type
        when :Unit then 0
        when /\AResult\[/ then report_result(value)
        else
          @stdout.puts(format_value(value))
          0
        end
      end

      def report_result(value)
        return 0 if value.variant == "Ok"

        @stderr.puts("error: #{value.fields.first.fields.last}")
        1
      end

      def main_return_type(program) = program.functions.find { |function| function.name == "main" }&.return_type

      def execute(program, trace, gc_stress)
        fds = Host::Fds.new(stdin: @stdin, stdout: @stdout, stderr: @stderr, file_system: @fs, args: @program_args)
        vm = VM.new(trace: trace ? @stderr : nil, heap: Heap.new(stress: gc_stress), fds: fds)
        [vm.run(program), vm.heap]
      ensure
        # Host の終了処理(安全網。ADR 0107・0113)。正常・Err・trap・`host_exit`・Host の例外のどの経路でも、raw のままなら戻す。
        fds&.restore_terminals
      end

      def print_gc_stats(heap)
        @stderr.puts("gc: #{heap.stats}")
        heap.stats.cycles.each_with_index { |cycle, i| @stderr.puts("gc[#{i}]: #{cycle}") }
      end

      def format_value(value) = value.is_a?(Array) || value.is_a?(Hash) ? Builtins.show(value) : display_value(value)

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
