# frozen_string_literal: true

module Luma
  class CLI
    # `luma native <src> -o <out>` と `luma native-asm <src>`(Issue #108、ADR 0121 N1-0、ADR 0122)。CLIが使う。
    # 経路: 型付きAST → HIR → MIR(Verifier 通過、最適化前) → Native::CodeGen → ELF。
    # 終了コード: 生成の成功0、コンパイル不正・CLI不正・未対応は2。生成した実行ファイルの実行時の trap は1(VM と同じ)。
    module NativeCommands
      private

      def native_command(command)
        output = command == "native" ? take_option("-o") : nil
        return usage_error("native needs -o <program>") if command == "native" && !output

        with_source do |source, _json|
          compiled = compile_native(source)
          next compiled if compiled.is_a?(Integer)

          command == "native" ? write_native(output, compiled) : print_native_asm(compiled)
        end
      end

      # 未対応(Native::Unsupported)は `native: 未対応: <理由>` を stderr に出して2。失敗したときは、出力ファイルを作らない。
      def compile_native(source)
        mir = lower_to_mir(source)
        render = ->(diagnostic) { diagnostic_text(diagnostic, source_for(diagnostic, source)) }
        Native::Compiler.new.compile(mir, render: render)
      rescue Native::Unsupported => e
        @stderr.puts("native: 未対応: #{e.message}")
        2
      rescue CompileError => e
        @stderr.puts(e.diagnostic.format(source_for(e.diagnostic, source)))
        2
      end

      # 実行ビット(0755)を固定する。umask に依らない。
      def write_native(output, compiled)
        status = write_file(output) { compiled.elf }
        File.chmod(0o755, output) if status.zero? && File.file?(output)
        status
      end

      def print_native_asm(compiled)
        @stdout.print(Native::Listing.format(compiled.assembled))
        0
      end
    end
  end
end
