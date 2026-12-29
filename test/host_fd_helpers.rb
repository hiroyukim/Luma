# frozen_string_literal: true

require "stringio"
require "array_helpers"

# Issue #58(SH0: Host の fd 操作)のテストで共有する偽I/Oと補助。実ファイル・実の標準入出力・ネットワークに触れない。
# 根拠: docs/spec/self_hosting.md 6節、ADR 0065 決定1・2、ADR 0066。
module HostFdHelpers
  include ArrayHelpers

  # Host::FileSystem#open(path, mode) の偽物。ファイルは files(パス => BINARYの文字列)。
  # read_chunk を指定すると、readpartial が要求より少なく返す(部分read)。write_chunk は write が書く上限(部分書込み)。
  class FakeFS
    attr_reader :files, :opened, :read_chunk, :write_chunk

    def initialize(files = {}, read_chunk: nil, write_chunk: nil, denied: [], directories: [])
      @files = files.transform_values(&:b)
      @read_chunk = read_chunk
      @write_chunk = write_chunk
      @denied = denied
      @directories = directories
      @opened = []
    end

    def open(path, mode)
      raise Errno::EACCES, path if @denied.include?(path)
      raise Errno::EISDIR, path if @directories.include?(path)
      raise Errno::ENOENT, path if mode == :read && !@files.key?(path)
      raise Errno::EIO, path if path == "/io-error"

      @files[path] = "".b if mode == :write
      @files[path] ||= "".b
      file = FakeFile.new(self, path, mode)
      @opened << file
      file
    end

    def unclosed = @opened.reject(&:closed?)
  end

  # 偽のファイル。読み位置を持ち、readpartial は EOF で EOFError(Rubyの IO と同じ)。
  class FakeFile
    def initialize(host, path, mode)
      @fs = host
      @path = path
      @mode = mode
      @pos = 0
      @closed = false
    end

    def closed? = @closed
    def close = (@closed = true)

    def readpartial(max)
      data = @fs.files.fetch(@path)
      raise EOFError, "end of file reached" if @pos >= data.bytesize

      take = [max, @fs.read_chunk || max].min
      chunk = data.byteslice(@pos, take)
      @pos += chunk.bytesize
      chunk
    end

    def write(bytes)
      count = [bytes.bytesize, @fs.write_chunk || bytes.bytesize].min
      @fs.files[@path] = @fs.files[@path] + bytes.byteslice(0, count)
      count
    end
  end

  FS_OPTIONS = %i[read_chunk write_chunk denied directories].freeze

  # files は `{ "/a" => "text" }`(波括弧なしでも渡せる)。文字列のキーはファイル、シンボルのキーは設定。
  NOT_FOUND = 1
  PERMISSION_DENIED = 2
  INVALID_INPUT = 3
  CLOSED = 7
  OTHER = 8

  def open_op(fds, path, mode) = fds.call(:FD_OPEN, [path, mode])
  def read_op(fds, handle, max) = fds.call(:FD_READ, [handle, max])
  def write_op(fds, handle, bytes) = fds.call(:FD_WRITE, [handle, bytes.b])
  def close_op(fds, handle) = fds.call(:FD_CLOSE, [handle])
  def taken_bytes(fds) = fds.call(:HOST_TAKE_BYTES, [])
  def taken_message(fds) = fds.call(:HOST_TAKE_ERROR, [])

  def new_fds(files = {}, stdin: "", args: [], **rest)
    files = files.merge(rest.reject { |key, _| key.is_a?(Symbol) })
    fs = FakeFS.new(files, **rest.slice(*FS_OPTIONS))
    out = StringIO.new
    err = StringIO.new
    stdin = StringIO.new(stdin) if stdin.is_a?(String) # 文字列以外(偽の端末など)はそのまま注入する
    fds = Luma::Host::Fds.new(stdin: stdin, stdout: out, stderr: err, file_system: fs, args: args)
    [fds, fs, out, err]
  end

  # 参照評価器・VM・--gc-stress のVMを、それぞれ新しい偽Hostで実行する。[結果, Fds, FakeFS, stdout] の列を返す。
  def run_three(text, files = {}, **)
    ast = parse(text)
    program = Luma::Compiler.new.compile(Luma::TypeChecker.new.check(ast))
    hosts = Array.new(3) { new_fds(files, **) }
    results = [
      Luma::Evaluator.new(fds: hosts[0][0]).evaluate(ast),
      Luma::VM.new(fds: hosts[1][0]).run(program),
      Luma::VM.new(fds: hosts[2][0], heap: Luma::Heap.new(stress: true)).run(program)
    ]
    results.zip(hosts).map { |result, (fds, fs, out, err)| { result: result, fds: fds, fs: fs, out: out, err: err } }
  end

  def each_run(text, files = {}, **, &)
    run_three(text, files, **).each(&)
  end
end
