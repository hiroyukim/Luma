# frozen_string_literal: true

require "stringio"
require "require_programs"

# 基本stdlib(Issue #25、ADR 0025)のテストで共有する偽I/Oと補助。実物のstdlib/とexamples/linesを使い、
# ユーザーのファイルとテキストは偽のHost::FileSystemで与える(ネットワーク・実ファイルに依存しない)。
module StdlibPrograms
  include RequirePrograms

  ROOT_DIR = File.expand_path("..", __dir__)
  STDLIB_DIR = File.join(ROOT_DIR, "stdlib")
  LINECOUNT_SOURCE = File.read(File.join(ROOT_DIR, "examples/lines/linecount.lm"))

  # hashにあるパスはそれを返し、stdlib/ 配下だけ実ファイルを読む。他は ENOENT。
  class StdlibFS
    def initialize(files)
      @files = files
    end

    def read(path)
      return @files.fetch(path) if @files.key?(path)
      return File.binread(path) if path.start_with?("#{STDLIB_DIR}/")

      raise Errno::ENOENT, path
    end
  end

  # StdlibFS を、Host::Fds が使う open(path, mode) へつなぐ(読みだけ。read_text が fd 経由になったため。ADR 0070)。
  # 無いパスは ENOENT。StringIO#readpartial は EOF で EOFError を投げるので、実ファイルと同じ振る舞いになる。
  class StdlibFdFS
    def initialize(files) = @fs = StdlibFS.new(files)

    def open(path, mode)
      raise Errno::EACCES, path unless mode == :read

      StringIO.new(@fs.read(path).b)
    end
  end

  RunOutcome = Struct.new(:result, :stdout)

  # 入口 text を /proj/main.lm として読み込み、参照評価器とVMの両方で実行する。[参照, VM] を返す。
  def run_both_with_host(text, files = {})
    fs = StdlibFS.new(files)
    program = Luma::Loader.new(file_system: fs).load(entry_source(text)).program
    typed = Luma::TypeChecker.new.check(program)
    ref_out = StringIO.new
    vm_out = StringIO.new
    ref = Luma::Evaluator.new(**host_options(fs, files, ref_out)).evaluate(program)
    vm = Luma::VM.new(**host_options(fs, files, vm_out)).run(Luma::Compiler.new.compile(typed))
    [RunOutcome.new(ref, ref_out.string), RunOutcome.new(vm, vm_out.string)]
  end

  def host_options(file_system, files, output)
    { console: Luma::Host::Console.new(output), text_files: Luma::Host::TextFiles.new(file_system), fds: fds_for(files) }
  end

  def fds_for(files)
    Luma::Host::Fds.new(stdin: StringIO.new, stdout: StringIO.new, stderr: StringIO.new,
                        file_system: StdlibFdFS.new(files))
  end

  def stdlib_error(text, files = {})
    fs = StdlibFS.new(files)
    program = Luma::Loader.new(file_system: fs).load(entry_source(text)).program
    Luma::TypeChecker.new.check(program)
    flunk "expected a CompileError"
  rescue Luma::CompileError => e
    e.diagnostic
  end

  def count_lines_program(text_literal_expr)
    "require \"linecount\"\n\ndef main: Int\n  LineCount::count(#{text_literal_expr})\nend\n"
  end
end
