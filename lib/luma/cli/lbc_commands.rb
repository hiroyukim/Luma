# frozen_string_literal: true

module Luma
  class CLI
    # build / exec / disasm / verify(.lbc、ADR 0015・0096)。CLIが使う。
    module LbcCommands
      private

      # luma build source.lm -o program.lbc(ADR 0015)。コンパイルに失敗したらファイルを作らない。
      def run_build
        output = take_option("-o")
        return usage_error("build needs -o <program.lbc>") unless output

        with_source do |source, _json|
          program = compile_source(source)
          # 複数ファイルのときは、Spanが指す本文を1つに決められないので埋め込まない(位置なしで報告する、ADR 0024)。
          text = Bytecode::Serializer.dump(program, source: @sources.length == 1 ? project_relative(source) : nil)
          write_file(output) { text }
        rescue CompileError => e
          @stderr.puts(e.diagnostic.format(source_for(e.diagnostic, source)))
          2
        end
      end

      # 埋め込むソースの識別は、プロジェクトroot(入口のあるディレクトリ)からの相対パスにする。絶対パスや、cwd・
      # 指定の仕方(相対/絶対)で変わる文字列を .lbc に入れないため(決定的な出力、self_hosting.md 3節、ADR 0068)。
      def project_relative(source)
        SourceFile.new(path: File.basename(source.path), text: source.text, id: source.id)
      end

      # luma exec program.lbc。読込みで必ずVerifierを通す。埋め込まれたソースがあればrunと同じ位置付きで報告する。
      def run_exec
        rejected = take_program_args
        return rejected if rejected

        options = { trace: !@argv.delete("--trace").nil?, gc_stress: !@argv.delete("--gc-stress").nil?,
                    gc_stats: !@argv.delete("--gc-stats").nil? }
        with_lbc do |program, source|
          finish_run(source, program, **options)
        end
      end

      def run_disasm
        with_lbc do |program, source|
          @stdout.print(Bytecode::Disassembler.new.disassemble(program, source: source))
          0
        end
      end

      # luma verify program.lbc(ADR 0096)。読込みと Verifier だけを行い、実行しない。合格なら stdout に1行、不合格は exec と同じ診断。
      def run_verify
        with_lbc do |program, _source|
          @stdout.puts("ok: verified #{program.instructions.length} instructions, " \
                       "#{program.functions.length} functions")
          0
        end
      end

      def with_lbc
        return usage_error("expected exactly one .lbc path") unless @argv.length == 1

        path = @argv.first
        begin
          text = @fs.read(path)
        rescue SystemCallError => e
          @stderr.puts("luma: cannot read #{path}: #{Host::FdErrors.system_message(e)}")
          return 2
        end
        program, source = Bytecode::Serializer.decode(text)
        verify_lbc(program, source) { yield program, source }
      rescue CompileError => e
        @stderr.puts(diagnostic_text(e.diagnostic, nil))
        2
      end

      # 読込み後は必ずVerifierを通す。失敗は、ソースが埋め込まれていれば位置付きで報告する。
      def verify_lbc(program, source)
        Bytecode::Verifier.new.verify(program)
        yield
      rescue CompileError => e
        @stderr.puts(diagnostic_text(e.diagnostic, source))
        2
      end

      # ソースが無い(.lbcに埋め込まれていない)ときは、位置を出さずcodeとメッセージだけを示す。
      def diagnostic_text(diagnostic, source)
        return diagnostic.format(source) if source

        Diagnostic.new(code: diagnostic.code, severity: diagnostic.severity, message: diagnostic.message,
                       primary_span: nil, notes: diagnostic.notes).format(nil)
      end

      def take_option(name)
        index = @argv.index(name)
        return nil unless index

        value = @argv[index + 1]
        @argv.slice!(index, 2)
        value
      end

      def write_file(path)
        @fs.write(path, yield)
        0
      rescue SystemCallError => e
        # OSのメッセージだけ(Rubyが足す ` @ rb_sysopen - path` は付けない。C1 と文言をそろえる、ADR 0092)。
        @stderr.puts("luma: cannot write #{path}: #{Host::FdErrors.system_message(e)}")
        2
      end
    end
  end
end
