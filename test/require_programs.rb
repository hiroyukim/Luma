# frozen_string_literal: true

require "module_programs"

# require の静的読込み(Issue #20、ADR 0024)のテストで共有する偽ファイル系と補助。
module RequirePrograms
  include ModulePrograms

  PROJECT = "/proj"
  STD = "/std"
  ENTRY_PATH = "/proj/main.lm"

  # 読んだパスを記録する偽のHost::FileSystem。無いパスは実物と同じ Errno::ENOENT。
  class FakeFS
    attr_reader :reads

    def initialize(files)
      @files = files
      @reads = []
    end

    def read(path)
      @reads << path
      @files.fetch(path) { raise Errno::ENOENT, path }
    end
  end

  MATH = <<~LUMA
    module Math
      def square(x: Int): Int
        x * x
      end
    end
  LUMA

  IO_LIB = <<~LUMA
    module IO
      def twice(x: Int): Int
        x + x
      end
    end
  LUMA

  ENTRY = <<~LUMA
    require "std/io"
    require "util/math"

    def main: Int
      IO::twice(3) + Math::square(4)
    end
  LUMA
  ENTRY_VALUE = 6 + 16

  def standard_files(extra = {})
    { "/std/io.lm" => IO_LIB, "/proj/util/math.lm" => MATH }.merge(extra)
  end

  def new_loader(files, fake: FakeFS.new(files))
    [Luma::Loader.new(file_system: fake, std_root: STD), fake]
  end

  def entry_source(text = ENTRY) = Luma::SourceFile.new(path: ENTRY_PATH, text: text, id: 0)

  def load_files(files, text = ENTRY) = new_loader(files).first.load(entry_source(text))

  def load_error(files, text = ENTRY)
    load_files(files, text)
    flunk "expected a CompileError"
  rescue Luma::CompileError => e
    e.diagnostic
  end

  # 参照評価器とVMの両方で実行する(読込み済みの1つのProgramを渡す)。
  def both_loaded(program)
    typed = Luma::TypeChecker.new.check(program)
    [Luma::Evaluator.new.evaluate(program), Luma::VM.new.run(Luma::Compiler.new.compile(typed))]
  end

  def literal_text(text, diagnostic) = span_text(text, diagnostic)
end
