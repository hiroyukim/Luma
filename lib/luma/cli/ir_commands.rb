# frozen_string_literal: true

module Luma
  class CLI
    # `luma hir` / `luma ir` と、`luma run --via mir|mir-interp`(Issue #26、ADR 0027)。CLIが使う。
    # 経路: 型付きAST → HIR → MIR → (MIR検証器) → [バイトコード → VM | MIRインタプリタ]。
    module IrCommands
      VIA = %w[ast mir mir-interp].freeze

      private

      def take_via
        index = @argv.index { |arg| arg == "--via" || arg.start_with?("--via=") }
        return "ast" unless index

        arg = @argv.delete_at(index)
        arg == "--via" ? @argv.delete_at(index).to_s : arg.delete_prefix("--via=")
      end

      def run_ir_command(command, source) = command == "hir" ? run_hir(source) : run_ir(source)

      def run_hir(source)
        @stdout.puts(HIR::Printer.new.print(lower_to_hir(source)).chomp)
        0
      rescue CompileError => e
        @stderr.puts(e.diagnostic.format(source_for(e.diagnostic, source)))
        2
      end

      def run_ir(source)
        @stdout.puts(MIR::Printer.new.print(lower_to_mir(source)).chomp)
        0
      rescue CompileError => e
        @stderr.puts(e.diagnostic.format(source_for(e.diagnostic, source)))
        2
      end

      def lower_to_hir(source) = HIR::Lowering.new.lower(typed_source(source))

      # 構築したMIRは、使う前に必ず検証する(内部の誤りを実行前に止める)。
      def lower_to_mir(source)
        mir = MIR::Lowering.new.lower(lower_to_hir(source))
        MIR::Verifier.new.verify(mir)
      end

      # 値・trap・終了コードの扱いは、既存の経路(ast)と同じ。違うのはコード生成までの道筋だけ。
      def run_via_mir(source, via, **)
        mir = lower_to_mir(source)
        return finish_mir_interp(source, mir) if via == "mir-interp"

        finish_run(source, MIR::BytecodeGen.new.generate(mir), **)
      rescue CompileError => e
        @stderr.puts(e.diagnostic.format(source_for(e.diagnostic, source)))
        2
      end

      def finish_mir_interp(source, mir)
        result = MIR::Interpreter.new.run(mir)
        return trap_exit(source, result.trap) if result.trapped?

        main = mir.functions.find { |function| function.symbol == mir.main }
        report_value(result.value, mir.types.name_of(main.return_type))
      end
    end
  end
end
