# frozen_string_literal: true

require "minitest/autorun" unless defined?(Minitest::Test)
require "stdlib_programs"

# Issue #61(SH1の単位3: Std::IO.puts を fd 1 への書込みで実装し直し、札方式・host_write_line・Host::Console・
# Host::TextFiles を廃止する)。根拠: docs/spec/self_hosting.md 6・7節(SH1)、ADR 0071(暫定)、
# ADR 0025 判断3・5・6(puts は常に1つの改行を足す。ADR 0071 で札方式の項を上書き)、ADR 0065 決定3、ADR 0066(fd 1 は標準出力)。
# すべて、参照評価器・VM・--gc-stress のVMの3つで同じ結果になることを確かめる(標準出力は偽の書込み先)。
class PutsFdTest < Minitest::Test # rubocop:disable Metrics/ClassLength -- 行数の大半は、検査対象のLumaのソース
  include StdlibPrograms

  # 書込みを記録する偽の標準出力。chunk があれば1回の write がそれ以下のバイト数だけ受け付ける(部分書込み)。
  class SinkOut
    attr_reader :data, :calls

    def initialize(chunk: nil)
      @chunk = chunk
      @data = "".b
      @calls = 0
    end

    def write(bytes)
      @calls += 1
      count = [bytes.bytesize, @chunk || bytes.bytesize].min
      @data << bytes.byteslice(0, count)
      count
    end

    def flush; end
  end

  # 進捗0(何も書かず 0 を返す)偽の標準出力。
  class ZeroOut < SinkOut
    def write(_bytes) = (@calls += 1) && 0
  end

  # 書込みが失敗する偽の標準出力(閉じた標準出力、EPIPE)。
  class BrokenOut < SinkOut
    def initialize(error)
      super()
      @error = error
    end

    def write(_bytes)
      @calls += 1
      raise @error
    end
  end

  Outcome = Struct.new(:result, :stdout, :stderr, :fds)

  EXECUTORS = ["reference evaluator", "VM", "VM --gc-stress"].freeze

  # text(std/io を require する)を、3つの実行で、それぞれ新しい偽の標準出力(make_out)で実行する。
  def run3(text, make_out = -> { SinkOut.new })
    program = Luma::Loader.new(file_system: StdlibFS.new({})).load(entry_source(text)).program
    bytecode = Luma::Compiler.new.compile(Luma::TypeChecker.new.check(program))
    Array.new(3) do |i|
      out = make_out.call
      err = SinkOut.new
      fds = Luma::Host::Fds.new(stdin: StringIO.new, stdout: out, stderr: err, file_system: StdlibFdFS.new({}))
      result =
        case i
        when 0 then Luma::Evaluator.new(fds: fds).evaluate(program)
        when 1 then Luma::VM.new(fds: fds).run(bytecode)
        else Luma::VM.new(fds: fds, heap: Luma::Heap.new(stress: true)).run(bytecode)
        end
      Outcome.new(result, out, err, fds)
    end
  end

  def agreeing(text, make_out = -> { SinkOut.new })
    runs = run3(text, make_out)
    runs.each_with_index { |run, i| assert_same_run(runs[0], run, EXECUTORS[i]) }
    runs[0]
  end

  def assert_same_run(first, run, label)
    refute run.result.trapped?, "#{label} trapped: #{run.result.inspect}"
    assert_equal first.result.value, run.result.value, "#{label} value differs"
    assert_equal first.stdout.data, run.stdout.data, "#{label} stdout differs"
    assert_equal first.stdout.calls, run.stdout.calls, "#{label} write count differs"
    assert_empty run.fds.open_handles, "#{label} leaked fds"
  end

  def main_unit(body) = "require \"std/io\"\n\ndef main: Unit\n#{body.lines.map { |l| "  #{l}" }.join}end\n"

  # --- 7節 SH1 / ADR 0025 判断6: puts は fd 1 へ、本文 + LF を1回の書込みで届ける ---

  def test_puts_writes_text_and_one_lf_to_the_standard_output
    run = agreeing(main_unit("puts(\"héllo\")\n"))
    assert_equal "héllo\n".b, run.stdout.data
    assert_equal "".b, run.stderr.data
  end

  def test_qualified_and_short_forms_are_the_same
    run = agreeing(main_unit("Std::IO.puts(\"a\")\nputs(\"b\")\n"))
    assert_equal "a\nb\n".b, run.stdout.data
  end

  def test_empty_text_is_one_lf_and_a_trailing_newline_gets_another
    run = agreeing(main_unit("puts(\"\")\nputs(\"x\\n\")\n"))
    assert_equal "\nx\n\n".b, run.stdout.data
  end

  def test_one_puts_is_one_write_when_the_sink_accepts_everything
    run = agreeing(main_unit("puts(\"abc\")\nputs(\"def\")\n"))
    assert_equal 2, run.stdout.calls
  end

  def test_puts_does_not_touch_fd_2_or_open_files
    run = agreeing(main_unit("puts(\"x\")\n"))
    assert_equal "".b, run.stderr.data
    assert_empty run.fds.open_handles
  end

  def test_fd_1_and_fd_2_stay_separate
    body = "puts(\"out\")\nn = host_write(2, to_bytes(\"err\\n\"))\nputs(\"#\{n}\")\n"
    run = agreeing(main_unit(body))
    assert_equal "out\n4\n".b, run.stdout.data
    assert_equal "err\n".b, run.stderr.data
  end

  def test_puts_value_is_unit_and_main_value_follows
    text = "require \"std/io\"\n\ndef main: Int\n  puts(\"a\")\n  7\nend\n"
    assert_equal 7, agreeing(text).result.value
  end

  # --- 部分write(ADR 0056 決定: write は一部だけ書いてよい。呼び手が残りを反復する) ---

  def test_partial_writes_deliver_the_whole_text_in_order
    [1, 2, 3, 5].each do |chunk|
      run = agreeing(main_unit("puts(\"日本語 ok\")\nputs(\"2行目\")\n"), -> { SinkOut.new(chunk: chunk) })
      assert_equal "日本語 ok\n2行目\n".b, run.stdout.data, "chunk #{chunk}"
      assert_operator run.stdout.calls, :>, 2, "chunk #{chunk}"
    end
  end

  # --- 進捗0・失敗・閉じた標準出力(ADR 0071 暫定判断: 失敗は捨てて、反復を打ち切る。従来はRuby例外が漏れていた) ---

  def test_zero_progress_stops_instead_of_looping_forever
    text = "require \"std/io\"\n\ndef main: Int\n  puts(\"abc\")\n  5\nend\n"
    run = agreeing(text, -> { ZeroOut.new })
    assert_equal 5, run.result.value
    assert_equal 1, run.stdout.calls
    assert_equal "".b, run.stdout.data
  end

  def test_write_failure_is_dropped_and_the_program_continues
    [Errno::EPIPE, IOError, Errno::EBADF].each do |error|
      text = "require \"std/io\"\n\ndef main: Int\n  puts(\"abc\")\n  puts(\"def\")\n  6\nend\n"
      run = agreeing(text, -> { BrokenOut.new(error) })
      assert_equal 6, run.result.value, error.name
      assert_equal 2, run.stdout.calls, error.name
    end
  end

  # --- 長い出力・差分(固定seed) ---

  def test_many_lines_with_random_chunking_agree_with_the_expected_text
    rng = Random.new(61)
    words = ["a", "bc", "日本", "héllo", "", "x y", "😀"]
    lines = Array.new(60) { Array.new(rng.rand(0..4)) { words[rng.rand(words.size)] }.join(" ") }
    body = lines.map { |l| "puts(#{l.inspect.gsub('#', '\#')})\n" }.join
    chunk = rng.rand(1..6)
    run = agreeing(main_unit(body), -> { SinkOut.new(chunk: chunk) })
    assert_equal lines.map { |l| "#{l}\n" }.join.b, run.stdout.data, "chunk #{chunk}"
  end

  # --- 廃止(ADR 0071): 札方式・host_write_line・Console・TextFiles ---

  RETIRED_BUILTINS = %w[host_write_line host_read_text host_take_text host_error_message].freeze

  def test_retired_builtins_are_gone
    RETIRED_BUILTINS.each { |name| refute Luma::Builtins::FUNCTIONS.key?(name), name }
    refute Luma::Builtins.const_defined?(:STREAM_OPCODES)
    %i[HOST_WRITE HOST_READ HOST_TAKE HOST_ERROR].each do |op|
      refute_includes Luma::Builtins::VM_OPCODES, op
    end
  end

  def test_retired_host_classes_are_gone
    refute Luma::Host.const_defined?(:Console, false)
    refute Luma::Host.const_defined?(:TextFiles, false)
  end

  def test_evaluator_and_vm_no_longer_take_console_or_text_files
    assert_raises(ArgumentError) { Luma::Evaluator.new(console: StringIO.new) }
    assert_raises(ArgumentError) { Luma::VM.new(text_files: Object.new) }
  end

  def test_using_a_retired_builtin_is_a_compile_error_at_the_call
    RETIRED_BUILTINS.each do |name|
      text = "def main: Unit\n  #{name}(\"x\")\nend\n"
      program = Luma::Loader.new(file_system: StdlibFS.new({})).load(entry_source(text)).program
      error = assert_raises(Luma::CompileError, name) { Luma::TypeChecker.new.check(program) }
      assert_equal text.index(name), error.diagnostic.primary_span.start_byte, name
    end
  end

  def test_retired_opcodes_are_rejected_by_the_verifier
    %i[HOST_WRITE HOST_READ HOST_TAKE HOST_ERROR].each do |op|
      spans = Array.new(2) { |i| Luma::Span.new(source_id: 0, start_byte: i, end_byte: i + 1) }
      instructions = [Luma::Bytecode::Instruction.new(opcode: op), Luma::Bytecode::Instruction.new(opcode: :HALT)]
      prog = Luma::Bytecode::Program.new(instructions: instructions, constants: [], spans: spans)
      error = assert_raises(Luma::CompileError, op.to_s) { Luma::Bytecode::Verifier.new.verify(prog) }
      assert_equal "LUMA-V001", error.diagnostic.code, op
    end
  end
end
