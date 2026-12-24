# frozen_string_literal: true

require "json"
require_relative "host/file_system"
require_relative "ast_printer"
require_relative "cli/lbc_commands"
require_relative "cli/execution"

module Luma
  # 終了コード: 成功0、プログラムtrap1、コンパイル・CLI不正2(設計書10節)。
  class CLI
    include LbcCommands
    include Execution

    USAGE = <<~TEXT
      usage: luma tokens <source.lm> [--json]
             luma ast <source.lm> [--json]
             luma run <source.lm> [--trace] [--gc-stress] [--gc-stats]
             luma build <source.lm> -o <program.lbc>
             luma exec <program.lbc> [--trace] [--gc-stress] [--gc-stats]
             luma disasm <program.lbc>
    TEXT

    def initialize(argv, stdout: $stdout, stderr: $stderr, file_system: Host::FileSystem.new)
      @argv = argv.dup
      @stdout = stdout
      @stderr = stderr
      @fs = file_system
    end

    def run
      command = @argv.shift
      case command
      when "tokens" then with_source { |source, json| run_tokens(source, json) }
      when "ast" then with_source { |source, json| run_ast(source, json) }
      when "run" then run_command
      when "build" then run_build
      when "exec" then run_exec
      when "disasm" then run_disasm
      else usage_error(command ? "unknown command: #{command}" : "no command given")
      end
    end

    private

    def run_command
      options = { trace: !@argv.delete("--trace").nil?, gc_stress: !@argv.delete("--gc-stress").nil?,
                  gc_stats: !@argv.delete("--gc-stats").nil? }
      with_source { |source, _json| run_program(source, **options) }
    end

    def with_source
      json = !@argv.delete("--json").nil?
      return usage_error("expected exactly one source path") unless @argv.length == 1

      path = @argv.first
      begin
        text = @fs.read(path)
      rescue SystemCallError => e
        @stderr.puts("luma: cannot read #{path}: #{e.message}")
        return 2
      end
      yield SourceFile.new(path: path, text: text), json
    end

    def run_tokens(source, json)
      tokens = Lexer.new(source).tokens
      json ? print_tokens_json(source, tokens) : print_tokens_text(source, tokens)
      0
    rescue CompileError => e
      @stderr.puts(e.diagnostic.format(source))
      2
    end

    def run_ast(source, json)
      ast = Parser.new(Lexer.new(source).tokens).parse
      @stdout.puts(json ? JSON.pretty_generate(ASTPrinter.new(source).to_h(ast)) : ast.to_s)
      0
    rescue CompileError => e
      @stderr.puts(e.diagnostic.format(source))
      2
    end

    # 値はstdout、trapと診断はstderr。trapは終了コード1、コンパイル不正は2。mainの戻り値はOS終了コードに使わない。
    # 工程: 構文解析 → 型検査(実行より先に報告する、ADR 0005) → エントリ検査 → コード生成 → Verifier → VM。
    # --gc-stressは毎割当てで回収し、--gc-statsはGC統計をstderrへ出す(ADR 0014)。結果は変わらない。
    def run_program(source, **)
      finish_run(source, compile_source(source), **)
    rescue CompileError => e
      @stderr.puts(e.diagnostic.format(source_for(e.diagnostic, source)))
      2
    end

    def compile_source(source)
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
      Compiler.new.compile(typed)
    end

    def print_tokens_text(source, tokens)
      tokens.each do |t|
        loc = source.location(t.span.start_byte)
        @stdout.puts(format("%-9s %d:%d [%d,%d) %s", t.type.to_s.upcase, loc.line, loc.column,
                            t.span.start_byte, t.span.end_byte, t.lexeme.inspect))
      end
    end

    def print_tokens_json(source, tokens)
      list = tokens.map do |t|
        loc = source.location(t.span.start_byte)
        t.to_h.merge(line: loc.line, column: loc.column)
      end
      @stdout.puts(JSON.pretty_generate(list))
    end

    def usage_error(message)
      @stderr.puts("luma: #{message}")
      @stderr.print(USAGE)
      2
    end
  end
end
