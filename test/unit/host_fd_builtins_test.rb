# frozen_string_literal: true

require "minitest/autorun" unless defined?(Minitest::Test)
require "host_fd_helpers"
require "host_fd_programs"
require "host_fd_random"
require "host_fd_gc_programs"

# Issue #58 受け入れ条件: 組込み7つの型検査、参照評価器・VM・--gc-stress の値の一致、失敗は値、固定seedの差分。
# 根拠: docs/spec/self_hosting.md 6節、ADR 0065 決定1・2、ADR 0066。
class HostFdBuiltinsTest < Minitest::Test
  include HostFdHelpers

  FILES = { "/data" => "\x01\x02\x03\x04\x05\x06\x07\x08\x09".b, "/f" => "".b }.freeze

  # --- 型検査(6節の型。プログラムの誤りは既存の診断で拒否) ---
  def test_the_builtin_signatures
    {
      "host_open(\"/a\", 0)" => "Int", "host_read(3, 1)" => "Int", "host_write(1, to_bytes(\"a\"))" => "Int",
      "host_close(3)" => "Int", "host_args()" => "Array[String]", "host_take_error_message()" => "String",
      "host_take_bytes()" => "Bytes"
    }.each do |expr, type|
      assert_nil error_code("def main: #{type}\n  #{expr}\nend\n"), expr
      refute_nil error_code("def main: Bool\n  #{expr}\nend\n"), "#{expr} must not be a Bool"
    end
  end

  def error_code(text)
    Luma::TypeChecker.new.check(parse(text))
    nil
  rescue Luma::CompileError => e
    e.diagnostic.code
  end

  def test_wrong_argument_types_are_rejected_with_existing_diagnostics
    [["host_open(1, 0)", "LUMA-T001"], ["host_open(\"a\", true)", "LUMA-T001"],
     ["host_read(\"3\", 1)", "LUMA-T001"], ["host_write(1, \"text\")", "LUMA-T001"],
     ["host_close(to_bytes(\"a\"))", "LUMA-T001"], ["host_open(\"a\")", "LUMA-T009"],
     ["host_args(1)", "LUMA-T009"], ["host_take_bytes(0)", "LUMA-T009"]].each do |expr, code|
      assert_equal code, error_of(main_of("x = #{expr}\n0")).code, expr
    end
  end

  # --- 値の一致(参照評価器・VM・--gc-stress) ---
  def test_read_loop_agrees_in_all_three_executors
    expected = ((1..9).sum * 100) + 3 # 4,4,1 バイトの3回
    each_run(HostFdPrograms::READ_ALL, FILES) do |run|
      refute run[:result].trapped?
      assert_equal expected, run[:result].value
      assert_empty run[:fds].open_handles, "no leaked fd"
    end
  end

  def test_partial_reads_through_the_fake_agree
    each_run(HostFdPrograms::READ_ALL, FILES.merge("/data" => "\x01\x02\x03\x04\x05".b), read_chunk: 2) do |run|
      assert_equal (15 * 100) + 3, run[:result].value # 2,2,1
    end
  end

  def test_all_builtins_agree_and_write_the_file
    # w=6(héllo は6バイト)、追記後 n=7・got=7、bad=NotFound(1)、msg="cannot open /none: No such file or directory"(44バイト)
    run_three(HostFdPrograms::ALL_BUILTINS).each do |run|
      assert_equal 6_070_754, run[:result].value
      assert_equal "héllo!".b, run[:fs].files["/out"]
      assert_empty run[:fds].open_handles
    end
  end

  def test_failures_are_values_not_traps
    each_run(HostFdPrograms::FAILURES, FILES) do |run|
      refute run[:result].trapped?, "failure must not trap"
      assert_equal 1737, run[:result].value # NotFound 1, Closed 7, InvalidInput 3, Closed 7
    end
  end

  def test_standard_streams
    each_run(HostFdPrograms::STDIO, {}, stdin: "héllo") do |run|
      assert_equal 6, run[:result].value
      assert_equal "héllo", run[:out].string
      assert_equal "err", run[:err].string
    end
  end

  def test_host_args_agree_and_survive_gc
    each_run(HostFdGcPrograms::ARGS, {}, args: ["ab", "世界", ""]) do |run|
      assert_equal (2 * 10) + 2 + (6 * 10) + 2 + 0, run[:result].value
    end
  end

  def test_taken_values_survive_gc_stress
    each_run(HostFdGcPrograms::TAKE_GC, FILES) { |run| assert_equal 44_009, run[:result].value }
  end

  # --- 固定seedのランダム入力(Rubyのオラクルと3者が一致) ---
  [1, 2, 3, 7, 42, 99, 2026, 31_337].each do |seed|
    define_method("test_seeded_random_reads_agree_#{seed}") do
      c = HostFdRandom.random_case(seed)
      runs = run_three(HostFdRandom.random_program(c[:maxes]), { "/r" => c[:content] }, read_chunk: c[:chunk])
      runs.each do |run|
        assert_equal HostFdRandom.expected(seed), run[:result].value, "seed #{seed}"
        assert_empty run[:fds].open_handles
      end
    end
  end

  # --- MIR化は範囲外(H001のまま) ---
  def test_hir_and_mir_paths_report_h001
    Dir.mktmpdir do |dir|
      path = File.join(dir, "p.lm")
      File.write(path, "def main: Int\n  host_close(host_open(\"/x\", 0))\nend\n")
      _out, err, status = run_luma("ir", path)
      assert_equal 2, status
      assert_includes err, "LUMA-H001"
    end
  end

  # --- 既存の札方式・Console・TextFiles は変更しない ---
  def test_existing_ticket_builtins_are_unchanged
    %w[host_write_line host_read_text host_take_text host_error_message].each do |name|
      assert Luma::Builtins::FUNCTIONS.key?(name), name
    end
    assert_equal %i[String], Luma::Builtins::FUNCTIONS["host_read_text"].params
    assert_equal :HOST_READ, Luma::Builtins::FUNCTIONS["host_read_text"].opcode
  end
end
