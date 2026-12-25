# frozen_string_literal: true

require "minitest/autorun" unless defined?(Minitest::Test)
require "bytes_builtins_helpers"

# Issue #53 受け入れ条件: --gc-stress とCLI(別プロセス)。根拠: ADR 0062、ADR 0014(GCのルート)、ADR 0027(MIR化は範囲外)。
class BytesBuiltinsCliTest < Minitest::Test
  include BytesBuiltinsHelpers

  # 割当てを伴う組込みの途中で、オペランドと結果が回収されない。
  GC_PROGRAM = <<~LUMA
    def churn(n: Int): Int
      j = 0
      while j < n
        junk = [j, j]
        j = j + 1
      end
      j
    end
    def step(i: Int): Int
      a = bytes_slice(to_bytes("héllo, 世界"), i % 5, 3)
      b = bytes_concat(a, bytes_from_array([33, i]))
      churn(3)
      case string_from_utf8(bytes_slice(b, 0, 1))
      in Some(s)
        bytesize(s) + byte_length(b)
      in None
        100
      end
    end
    def main: Int
      total = 0
      i = 0
      while i < 15
        total = total + step(i)
        i = i + 1
      end
      total
    end
  LUMA

  def test_gc_stress_keeps_operands_alive_during_the_builtins
    ref, vm, stress = all_three(GC_PROGRAM)
    refute_nil ref.value
    assert_equal ref.value, vm.value
    assert_equal ref.value, stress.value
  end

  def test_the_gc_stress_heap_collects_during_the_run
    program = Luma::Compiler.new.compile(Luma::TypeChecker.new.check(parse(GC_PROGRAM)))
    heap = Luma::Heap.new(stress: true)
    Luma::VM.new(heap: heap).run(program)
    assert_operator heap.stats.collections, :>, 0
  end

  def test_cli_run_and_gc_stress_agree
    text, expected = BytesBuiltinsValues::VALUES["decode of multibyte text counts scalars, not bytes"]
    with_program(text) do |path|
      assert_equal ["#{expected}\n", "", 0], run_luma("run", path)
      assert_equal ["#{expected}\n", "", 0], run_luma("run", "--gc-stress", path)
    end
  end

  def test_cli_trap_reports_the_code_on_stderr_with_exit_code_one
    text, code, = BytesBuiltinsTraps::TRAPS["slice past the end"]
    with_program(text) do |path|
      out, err, status = run_luma("run", path)
      assert_equal "", out
      assert_includes err, code
      assert_equal 1, status
    end
  end

  # MIR化は範囲外: Bytes を使う組込みは従来どおり LUMA-H001。
  def test_ir_still_reports_h001
    with_program(BytesBuiltinsValues::VALUES["get returns a byte"].first) do |path|
      out, err, code = run_luma("ir", path)
      assert_equal 2, code
      assert_equal "", out
      assert_includes err, "LUMA-H001"
    end
  end
end
