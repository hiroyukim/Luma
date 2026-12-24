# frozen_string_literal: true

require "json"
require_relative "host/file_system"
require_relative "ast_printer"

module Luma
  # 終了コード: 成功0、プログラムtrap1、コンパイル・CLI不正2(設計書10節)。
  class CLI
    USAGE = <<~TEXT
      usage: luma tokens <source.lm> [--json]
             luma ast <source.lm> [--json]
             luma run <source.lm> [--trace]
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
      else usage_error(command ? "unknown command: #{command}" : "no command given")
      end
    end

    private

    def run_command
      trace = !@argv.delete("--trace").nil?
      with_source { |source, _json| run_program(source, trace: trace) }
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

    # 値はstdout、trapと診断はstderr。trapは終了コード1、コンパイル不正は2。
    def run_program(source, trace: false)
      ast = Parser.new(Lexer.new(source).tokens).parse
      TypeChecker.new.check(ast) # 型エラーは実行より先に報告する(ADR 0005)
      return unsupported_exit unless ASTPrinter.arithmetic_only?(ast)

      result = VM.new(trace: trace ? @stderr : nil).run(Compiler.new.compile(ast))
      return trap_exit(source, result.trap) if result.trapped?

      @stdout.puts(result.value)
      0
    rescue CompileError => e
      @stderr.puts(e.diagnostic.format(source))
      2
    end

    # M4の構文は観察(tokens/ast)のみ。型検査と実行は未実装なので、成功を装わず未対応と伝える。
    def unsupported_exit
      @stderr.puts("luma: run does not support this syntax yet (only arithmetic expressions; " \
                   "M4 execution is not implemented)")
      2
    end

    def trap_exit(source, diagnostic)
      @stderr.puts(diagnostic.format(source))
      1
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
