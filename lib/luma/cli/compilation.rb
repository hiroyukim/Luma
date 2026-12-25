# frozen_string_literal: true

module Luma
  class CLI
    # `luma run` の入口と、読込み・型検査・コード生成の工程。CLIが使う。
    module Compilation
      private

      def run_command
        rejected = take_program_args
        return rejected if rejected

        options = { trace: !@argv.delete("--trace").nil?, gc_stress: !@argv.delete("--gc-stress").nil?,
                    gc_stats: !@argv.delete("--gc-stats").nil? }
        via = take_via
        unless IrCommands::VIA.include?(via)
          return usage_error("unknown --via value: #{via} (#{IrCommands::VIA.join(', ')})")
        end

        with_source { |source, _json| run_program(source, via: via, **options) }
      end

      # 値はstdout、trapと診断はstderr。trapは終了コード1、コンパイル不正は2。mainの戻り値はOS終了コードに使わない。
      # 工程: 構文解析 → 型検査(実行より先に報告する、ADR 0005) → エントリ検査 → コード生成 → Verifier → VM。
      # --gc-stressは毎割当てで回収し、--gc-statsはGC統計をstderrへ出す(ADR 0014)。結果は変わらない。
      def run_program(source, via: "ast", **)
        return run_via_mir(source, via, **) unless via == "ast"

        finish_run(source, compile_source(source), **)
      rescue CompileError => e
        @stderr.puts(e.diagnostic.format(source_for(e.diagnostic, source)))
        2
      end

      def compile_source(source) = Compiler.new.compile(typed_source(source))

      # 読込み・型検査・エントリ検査までを行い、型付きASTを返す(コード生成の前まで。hir・irもここから始まる)。
      def typed_source(source)
        loader = Loader.new(file_system: @fs)
        ast = begin
          loader.load(source).program # requireを読み込んで1つのProgramにする(ADR 0024)
        ensure
          @sources = loader.sources # 読込みに失敗しても、診断の位置にこの一覧を使う
        end
        checker = TypeChecker.new
        typed = checker.check(ast)
        checker.warnings.each { |warning| @stderr.puts(warning.format(source_for(warning, source))) } # 警告は実行を止めない
        Entry.find_main(ast) if Entry.definitions?(ast)
        typed
      end
    end
  end
end
