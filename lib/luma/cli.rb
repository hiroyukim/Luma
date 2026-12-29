# frozen_string_literal: true

require_relative "host/file_system"
require_relative "cli/lbc_commands"
require_relative "cli/execution"
require_relative "cli/ir_commands"
require_relative "cli/compilation"
require_relative "cli/native_commands"

module Luma
  # 終了コード: 成功0、プログラムtrap1、コンパイル・CLI不正2(設計書10節)。
  class CLI
    include LbcCommands
    include Execution
    include IrCommands
    include Compilation
    include NativeCommands

    # native / native-asm(Issue #108)は、C1(compiler/cli.lm)が同じ文言の USAGE を持ち差分テストで一致を見るため、ここには載せない(ADR 0122)。
    USAGE = <<~TEXT
      usage: luma tokens <source.lm> [--json]
             luma ast <source.lm> [--json]
             luma hir <source.lm>
             luma ir <source.lm> [--ssa|--opt|--egraph]
             luma run <source.lm> [--via ast|mir|mir-interp|ssa|ssa-interp|opt|opt-interp|egraph|egraph-interp] [--trace] [--gc-stress] [--gc-stats] [-- args...]
             luma build <source.lm> -o <program.lbc>
             luma exec <program.lbc> [--trace] [--gc-stress] [--gc-stats] [-- args...]
             luma disasm <program.lbc>
             luma verify <program.lbc>
    TEXT

    def initialize(argv, stdout: $stdout, stderr: $stderr, file_system: Host::FileSystem.new, stdin: $stdin)
      @argv = argv.dup
      @stdout = stdout
      @stderr = stderr
      @stdin = stdin
      @fs = file_system
      @program_args = []
    end

    def run
      command = @argv.shift
      case command
      when "tokens" then with_source { |source, json| run_tokens(source, json) }
      when "ast" then with_source { |source, json| run_ast(source, json) }
      when "hir", "ir" then ir_command(command)
      when "run" then run_command
      when "build", "exec", "disasm", "verify" then lbc_command(command)
      when "native", "native-asm" then native_command(command)
      else usage_error(command ? "unknown command: #{command}" : "no command given")
      end
    end

    private

    # .lbc を扱うコマンド(build・exec・disasm・verify。ADR 0015・0096)。
    def lbc_command(command)
      case command
      when "build" then run_build
      when "exec" then run_exec
      when "disasm" then run_disasm
      else run_verify
      end
    end

    def with_source
      json = !@argv.delete("--json").nil?
      return usage_error("expected exactly one source path") unless @argv.length == 1

      path = @argv.first
      begin
        text = @fs.read(path)
      rescue SystemCallError => e
        @stderr.puts("luma: cannot read #{path}: #{Host::FdErrors.system_message(e)}")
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
      @stdout.puts(json ? JsonWriter.pretty(ASTPrinter.new(source).to_h(ast)) : ast.to_s)
      0
    rescue CompileError => e
      @stderr.puts(e.diagnostic.format(source))
      2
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
      @stdout.puts(JsonWriter.pretty(list))
    end

    def usage_error(message)
      @stderr.puts("luma: #{message}")
      @stderr.print(USAGE)
      2
    end
  end
end
