# frozen_string_literal: true

module Luma
  class CLI
    # `luma hir` / `luma ir [--ssa|--opt|--egraph]` と、`luma run --via mir|mir-interp|ssa|ssa-interp|opt|opt-interp|
    # egraph|egraph-interp`(Issue #26・#27・#29、ADR 0027・0028・0031)。CLIが使う。
    # 経路: 型付きAST → HIR → MIR → (MIR検証器) → [SSA構築 → [最適化 → [e-graph]]] → [バイトコード → VM | MIRインタプリタ]。
    module IrCommands
      VIA = %w[ast mir mir-interp ssa ssa-interp opt opt-interp egraph egraph-interp].freeze
      SSA_MODES = %i[opt egraph].freeze

      private

      def take_via
        index = @argv.index { |arg| arg == "--via" || arg.start_with?("--via=") }
        return "ast" unless index

        arg = @argv.delete_at(index)
        arg == "--via" ? @argv.delete_at(index).to_s : arg.delete_prefix("--via=")
      end

      # `luma ir` だけが --ssa / --opt / --egraph を取る(--opt はSSA構築を、--egraph はSSA構築と基本最適化を含む。
      # 複数あれば --egraph、--opt、--ssa の順に強いものを採る)。
      def ir_command(command)
        mode = command == "ir" ? take_ir_mode : :mir
        with_source { |source, _json| command == "hir" ? run_hir(source) : run_ir(source, mode) }
      end

      def take_ir_mode
        ssa = !@argv.delete("--ssa").nil?
        opt = !@argv.delete("--opt").nil?
        egraph = !@argv.delete("--egraph").nil?
        return :egraph if egraph
        return :opt if opt

        ssa ? :ssa : :mir
      end

      def run_hir(source)
        @stdout.puts(HIR::Printer.new.print(lower_to_hir(source)).chomp)
        0
      rescue CompileError => e
        @stderr.puts(e.diagnostic.format(source_for(e.diagnostic, source)))
        2
      end

      def run_ir(source, mode)
        result = optimize_mir(lower_to_mir(source, mode == :mir ? :mir : :ssa), mode)
        @stdout.puts(MIR::Printer.new.print(result.program).chomp)
        print_optimization_log(result.log) if SSA_MODES.include?(mode)
        0
      rescue CompileError => e
        @stderr.puts(e.diagnostic.format(source_for(e.diagnostic, source)))
        2
      end

      def lower_to_hir(source) = HIR::Lowering.new.lower(typed_source(source))

      # 構築したMIRは、使う前に必ず検証する(内部の誤りを実行前に止める)。modeは :mir | :ssa | :opt。
      def lower_to_mir(source, mode = :mir)
        mir = MIR::Lowering.new.lower(lower_to_hir(source))
        MIR::Verifier.new.verify(mir)
        mode == :mir ? mir : MIR::SSABuilder.new.build(mir)
      end

      def optimize_mir(program, mode)
        return MIR::Optimizer::Result.new(program: program, log: []) unless SSA_MODES.include?(mode)

        # e-graphは基本最適化の後に1回走らせ、結果をもう一度基本最適化に通す(ADR 0031)。
        MIR::Optimizer.new(egraph: (MIR::EGraph::Pass.new if mode == :egraph)).optimize(program)
      end

      def print_optimization_log(log)
        @stdout.puts("optimization log:")
        @stdout.puts(log.empty? ? "  (no change)" : MIR::Optimizer::LogPrinter.new.print(log))
      end

      # 値・trap・終了コードの扱いは、既存の経路(ast)と同じ。違うのはコード生成までの道筋だけ。
      def run_via_mir(source, via, **)
        mode = via.delete_suffix("-interp").to_sym
        mir = optimize_mir(lower_to_mir(source, SSA_MODES.include?(mode) ? :ssa : mode), mode).program
        return finish_mir_interp(source, mir, **) if via.end_with?("-interp")

        finish_run(source, MIR::BytecodeGen.new.generate(mir), **)
      rescue CompileError => e
        @stderr.puts(e.diagnostic.format(source_for(e.diagnostic, source)))
        2
      end

      # MIRインタプリタはバイトコードを介さないので --trace は使わない。--gc-stress・--gc-stats は自作Heapに効く(ADR 0030)。
      def finish_mir_interp(source, mir, gc_stress: false, gc_stats: false, **)
        interpreter = MIR::Interpreter.new(heap: Heap.new(stress: gc_stress))
        result = interpreter.run(mir)
        print_gc_stats(interpreter.heap) if gc_stats
        return trap_exit(source, result.trap) if result.trapped?

        main = mir.functions.find { |function| function.symbol == mir.main }
        report_value(result.value, mir.types.name_of(main.return_type))
      end
    end
  end
end
