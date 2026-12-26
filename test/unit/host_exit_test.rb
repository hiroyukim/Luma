# frozen_string_literal: true

require "minitest/autorun" unless defined?(Minitest::Test)
require "host_fd_helpers"

# Issue #69 受け入れ条件: `host_exit(code: Int): Unit`(Host ABI)。
# 根拠: ADR 0073 決定1、ADR 0065・0066(fd 命令の追加方法)、ADR 0015(.lbc の互換追加)、docs/spec/self_hosting.md 6節。
class HostExitTest < Minitest::Test
  include HostFdHelpers

  def exiting(code, extra = "")
    "def main: Int\n  #{extra}\n  host_exit(#{code})\n  7\nend\n"
  end

  # --- 型検査(ADR 0073 決定1: 名前と型) ---
  def test_signature_is_int_to_unit
    assert_nil error_code("def main: Unit\n  host_exit(1)\nend\n")
    refute_nil error_code("def main: Int\n  host_exit(1)\nend\n"), "host_exit returns Unit"
    assert_equal "LUMA-T001", error_code("def main: Unit\n  host_exit(\"1\")\nend\n")
    assert_equal "LUMA-T001", error_code("def main: Unit\n  host_exit(true)\nend\n")
    assert_equal "LUMA-T009", error_code("def main: Unit\n  host_exit()\nend\n")
    assert_equal "LUMA-T009", error_code("def main: Unit\n  host_exit(1, 2)\nend\n")
  end

  def error_code(text)
    Luma::TypeChecker.new.check(parse(text))
    nil
  rescue Luma::CompileError => e
    e.diagnostic.code
  end

  # --- 呼ぶとその場で終了し、code が終了コード。戻らない(ADR 0073 決定1) ---
  def test_exit_codes_0_1_2_255_in_all_three_executors
    [0, 1, 2, 255].each do |code|
      each_run(exiting(code, "host_write(1, to_bytes(\"before\"))")) do |run|
        refute run[:result].trapped?, "code #{code}"
        assert_equal code, run[:result].exit_code
        assert_predicate run[:result], :exited?
        assert_equal "before", run[:out].string, "output written before exit still arrives"
      end
    end
  end

  def test_exit_does_not_return_so_later_code_does_not_run
    text = "def main: Int\n  host_exit(3)\n  host_write(1, to_bytes(\"after\"))\n  7\nend\n"
    each_run(text) do |run|
      assert_equal 3, run[:result].exit_code
      assert_equal "", run[:out].string
      assert_nil run[:result].value
    end
  end

  def test_a_normal_run_has_no_exit_code
    each_run("def main: Int\n  7\nend\n") do |run|
      refute_predicate run[:result], :exited?
      assert_equal 7, run[:result].value
    end
  end

  # --- 範囲外は trap(実装バグではない)。位置は呼出し式 ---
  def test_out_of_range_codes_trap
    [256, -1, 1000].each do |code|
      src = exiting(code)
      each_run(src) do |run|
        assert_predicate run[:result], :trapped?, code.to_s
        refute_predicate run[:result], :exited?
        assert_equal "LUMA-R008", run[:result].trap.code
        span = run[:result].trap.primary_span
        assert_equal "host_exit(#{code})", src.byteslice(span.start_byte...span.end_byte)
      end
    end
  end

  # --- defer は走らせない(ADR 0073 決定1) ---
  def test_defers_in_the_calling_function_and_callers_do_not_run
    text = "def inner: Unit\n  defer do\n    host_write(1, to_bytes(\"a\"))\n    ()\n  end\n  host_exit(4)\nend\n" \
           "def main: Int\n  defer do\n    host_write(1, to_bytes(\"b\"))\n    ()\n  end\n  inner()\n  0\nend\n"
    each_run(text) do |run|
      assert_equal 4, run[:result].exit_code
      assert_equal "", run[:out].string
    end
  end

  # --- fd の台帳: 通常終了と同じ扱い(未 close はそのまま台帳に残り、検査できる) ---
  def test_unclosed_fd_stays_in_the_ledger_like_a_normal_termination
    text = "def main: Int\n  fd = host_open(\"/f\", 0)\n  host_exit(5)\n  fd\nend\n"
    each_run(text, "/f" => "x") do |run|
      assert_equal 5, run[:result].exit_code
      assert_equal [3], run[:fds].open_handles
      assert_equal 1, run[:fs].unclosed.length
    end
    normal = run_three("def main: Int\n  host_open(\"/f\", 0)\nend\n", "/f" => "x")
    normal.each { |run| assert_equal [3], run[:fds].open_handles }
  end
end
