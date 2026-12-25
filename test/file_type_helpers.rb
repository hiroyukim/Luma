# frozen_string_literal: true

require "stringio"
require "stdlib_programs"
require "host_fd_helpers"

# Issue #61(SH1の最初の単位: File 型と read_all・write_all・close_quietly、書出しバッファ)のテストの補助。
# 実物の stdlib/(std/file)をLoaderで読み、偽のHost::Fds(偽ファイル系)で、参照評価器・VM・--gc-stress のVMを実行する。
# 実ファイル・実の標準入出力に触れない。根拠: docs/spec/self_hosting.md 6・7節、ADR 0065・0066・0069。
module FileTypeHelpers # rubocop:disable Metrics/ModuleLength -- 行数の大半は、検査対象のLumaのソース
  include StdlibPrograms
  include HostFdHelpers

  # 読み・書きの失敗と書込み回数を観察できる偽ファイル系。
  #  - "/flaky" の読みは、最初の flaky_after バイトを返した後、Errno::EIO(部分成功の後の失敗)。
  #  - "/full" への書込みは、full_after バイトを受け付けた後、Errno::ENOSPC。
  #  - writes は実ファイルへ届いた write の回数(バッファの観察用)。
  class ProbeFS < HostFdHelpers::FakeFS
    attr_reader :writes
    attr_accessor :flaky_after, :full_after

    def initialize(files = {}, flaky_after: 2, full_after: 3, **)
      super(files, **)
      @flaky_after = flaky_after
      @full_after = full_after
      @writes = 0
    end

    def open(path, mode)
      file = super
      probe = ProbeFile.new(self, path, mode)
      @opened[@opened.index(file)] = probe
      probe
    end

    def count_write = @writes += 1
  end

  # 偽のファイル(ProbeFS 用)。
  class ProbeFile < HostFdHelpers::FakeFile
    def initialize(host, path, mode)
      super
      @host = host
      @path = path
    end

    def readpartial(max)
      raise Errno::EIO, "flaky" if @path == "/flaky" && @pos >= @host.flaky_after

      max = [max, @host.flaky_after - @pos].min if @path == "/flaky"
      super
    end

    def write(bytes)
      @host.count_write
      if @path == "/full"
        room = @host.full_after - @host.files[@path].bytesize
        raise Errno::ENOSPC, "full" if room <= 0

        bytes = bytes.byteslice(0, room)
      end
      super
    end
  end

  Run = Struct.new(:result, :out, :fds, :fs)

  # ソース text(std/file を require する)を、参照評価器・VM・--gc-stress のVMで、それぞれ新しい偽Hostで実行する。
  def run_file_program(text, files = {}, **fs_options)
    program = Luma::Loader.new(file_system: StdlibFS.new({})).load(entry_source(text)).program
    bytecode = Luma::Compiler.new.compile(Luma::TypeChecker.new.check(program))
    Array.new(3) { |i| execute(i, program, bytecode, files, fs_options) }
  end

  def execute(index, program, bytecode, files, fs_options)
    fs = ProbeFS.new(files, **fs_options)
    out = StringIO.new
    fds = Luma::Host::Fds.new(stdin: StringIO.new, stdout: StringIO.new, stderr: StringIO.new, file_system: fs)
    console = Luma::Host::Console.new(out)
    result =
      case index
      when 0 then Luma::Evaluator.new(console: console, fds: fds).evaluate(program)
      when 1 then Luma::VM.new(console: console, fds: fds).run(bytecode)
      else Luma::VM.new(console: console, fds: fds, heap: Luma::Heap.new(stress: true)).run(bytecode)
      end
    Run.new(result, out.string, fds, fs)
  end

  EXECUTORS = ["reference evaluator", "VM", "VM --gc-stress"].freeze

  # 3つの実行が同じ(trapなし・標準出力・ファイルの中身・閉じ忘れ)ことを確かめ、1つ目の実行を返す。
  def run_agreeing(text, files = {}, **fs_options)
    runs = run_file_program(text, files, **fs_options)
    runs.each_with_index { |run, i| assert_same_run(runs[0], run, EXECUTORS[i]) }
    runs[0]
  end

  def assert_same_run(first, run, label)
    refute run.result.trapped?, "#{label} trapped: #{run.result.inspect}"
    assert_equal first.out, run.out, "#{label} output differs"
    assert_equal first.fs.files, run.fs.files, "#{label} files differ"
    assert_equal first.fs.writes, run.fs.writes, "#{label} write counts differ"
    assert_equal first.fds.open_handles, run.fds.open_handles, "#{label} leaked fds differ"
  end

  PRELUDE = <<~LUMA
    require "std/io"
    require "std/file"
    require "std/bytes"

    def kind_name(k: IoKind): String
      case k
      in NotFound
        "NotFound"
      in PermissionDenied
        "PermissionDenied"
      in InvalidInput
        "InvalidInput"
      in InvalidData
        "InvalidData"
      in UnexpectedEof
        "UnexpectedEof"
      in WriteZero
        "WriteZero"
      in Closed
        "Closed"
      in Other
        "Other"
      end
    end

    def text_of(b: Bytes): String
      case string_from_utf8(b)
      in Some(s)
        s
      in None
        "?"
      end
    end

    def unit_str(r: Result[Unit, IoError]): String
      case r
      in Ok(_)
        "ok"
      in Err(e)
        kind_name(e.kind)
      end
    end

    def int_str(r: Result[Int, IoError]): String
      case r
      in Ok(n)
        "ok\#{n}"
      in Err(e)
        kind_name(e.kind)
      end
    end

    def read_str(r: Result[Option[Bytes], IoError]): String
      case r
      in Ok(o)
        case o
        in Some(b)
          "[\#{text_of(b)}]"
        in None
          "eof"
        end
      in Err(e)
        kind_name(e.kind)
      end
    end

    def bytes_str(r: Result[Bytes, IoError]): String
      case r
      in Ok(b)
        "<\#{text_of(b)}>"
      in Err(e)
        kind_name(e.kind)
      end
    end

    # テストの誤り(open の失敗)は表示して、閉じた File を返す。
    def must_open(path: String, mode: Int): File
      case Std::File.open(path, mode)
      in Ok(f)
        f
      in Err(e)
        puts("open failed: \#{kind_name(e.kind)} \#{e.message}")
        File.new(fd: 0 - 1, state: [1])
      end
    end
  LUMA

  # PRELUDE + body(main の中身)。main は Unit。観察は puts で標準出力へ。
  def file_program(body)
    "#{PRELUDE}\ndef main: Unit\n#{body.lines.map { |l| "  #{l}" }.join}  ()\nend\n"
  end

  # body を3つの実行で動かし、標準出力の行を返す。
  def lines_of(body, files = {}, **)
    run_agreeing(file_program(body), files, **).out.lines.map(&:chomp)
  end
end
