# frozen_string_literal: true

require "minitest/autorun" unless defined?(Minitest::Test)
require "defer_helpers"

# Issue #17(呼出しをまたぐ巻き戻し、再帰の上限、資源窓口のtrap)。受け入れ条件: 逆順実行、return・Err伝播・trapの全経路、defer中の追加失敗は元の失敗に付加、
# 資源(Host経由の偽I/O)が全経路でclose。参照評価器とVM(通常・GC stress)の値・trap・close順が一致する。
# 根拠: compiler_blueprint 3.4(deferは関数終了時に逆順。return・Err伝播・trap。defer中の追加失敗は元の失敗に付加)、
# 12節 M6、ADR 0020。
class DeferUnwindM6Test < Minitest::Test
  include DeferHelpers

  def value_of(text)
    result = agreed(text)
    refute result.vm.trapped?, result.vm.trap.inspect
    result.vm.value
  end

  def trap_of(text)
    result = agreed(text)
    assert result.vm.trapped?
    result.vm.trap
  end

  def test_trap_unwinds_every_caller_frame_innermost_first
    functions = <<~LUMA
      def inner(z: Int): Int
        h = open_resource("inner")
        defer do
          close_resource(h)
        end
        10 / z
      end
      def outer(z: Int): Int
        h = open_resource("outer")
        defer do
          close_resource(h)
        end
        inner(z) + 1
      end
    LUMA
    result = agreed(defer_prog(functions, "outer(0)"))
    assert result.vm.trapped?
    assert_equal [2, 1], result.vm_resources.closed # inner(ハンドル2)、outer(ハンドル1)
  end

  def test_failure_in_a_function_called_from_a_defer_unwinds_that_function_and_attaches
    functions = <<~LUMA
      def cleanup(z: Int): Unit
        h = open_resource("cleanup")
        defer do
          close_resource(h)
        end
        ignored = 1 / z
      end
      def work(z: Int): Int
        defer do
          cleanup(z)
        end
        10 / z
      end
    LUMA
    trap = trap_of(defer_prog(functions, "work(0)"))
    assert_equal 1, trap.notes.length
    result = outcome(defer_prog(functions, "work(0)"))
    assert_equal [1], result.vm_resources.closed
  end

  def test_trap_in_a_defer_body_unwinds_without_closing_what_was_never_registered
    work = "def work(z: Int): Int\n  a = 1 / z\n  defer do\n    close_resource(1)\n  end\n  a\nend\n"
    result = agreed(defer_prog(work, "work(0)"))
    assert result.vm.trapped?
    assert_empty result.vm_resources.closed # trapはdeferの登録より前。実行されない
  end

  def test_recursion_overflow_still_runs_all_registered_defers
    work = "def deep(n: Int): Int\n  h = open_resource(\"d\")\n  defer do\n    close_resource(h)\n  end\n  " \
           "deep(n + 1)\nend\n"
    result = agreed(defer_prog(work, "deep(0)"))
    assert_equal "LUMA-R002", result.vm.trap.code
    assert_empty result.vm_resources.open_handles
    assert_operator result.vm_resources.closed.length, :>, 100
    assert_empty result.vm.trap.notes
  end

  # 資源の窓口(Host経由)。存在しないハンドルのcloseはtrap(LUMA-R005)で、評価器とVMで一致する。
  def test_closing_an_unknown_handle_traps_r005
    text = defer_prog("", "close_resource(99)\n0")
    trap = trap_of(text)
    assert_equal "LUMA-R005", trap.code
    assert_equal text.index("close_resource(99)"), trap.primary_span.start_byte
  end

  def test_double_close_is_reported_as_r005
    text = defer_prog("", "h = open_resource(\"x\")\nclose_resource(h)\nclose_resource(h)\n0")
    assert_equal "LUMA-R005", trap_of(text).code
  end
end
