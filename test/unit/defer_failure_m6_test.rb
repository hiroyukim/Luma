# frozen_string_literal: true

require "minitest/autorun" unless defined?(Minitest::Test)
require "defer_helpers"

# Issue #17(defer中の追加失敗の付加、巻き戻し、資源窓口のtrap)。受け入れ条件: 逆順実行、return・Err伝播・trapの全経路、defer中の追加失敗は元の失敗に付加、
# 資源(Host経由の偽I/O)が全経路でclose。参照評価器とVM(通常・GC stress)の値・trap・close順が一致する。
# 根拠: compiler_blueprint 3.4(deferは関数終了時に逆順。return・Err伝播・trap。defer中の追加失敗は元の失敗に付加)、
# 12節 M6、ADR 0020。
class DeferFailureM6Test < Minitest::Test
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

  # 受け入れ条件3: defer中の追加失敗は元の失敗に付加(元がtrapなら元が主、追加は notes に残る)。
  def test_failure_in_defer_is_attached_to_the_original_trap
    work = "def work(z: Int): Int\n  defer do\n    ignored = 1 % z\n  end\n  10 / z\nend\n"
    text = defer_prog(work, "work(0)")
    trap = trap_of(text)
    assert_equal "LUMA-R001", trap.code
    assert_includes trap.message, "(/)"
    assert_equal text.index("10 / z"), trap.primary_span.start_byte
    assert_equal 1, trap.notes.length
    assert_includes trap.notes.first, "LUMA-R001"
    assert_includes trap.notes.first, "(%)"
    start = text.index("1 % z")
    assert_includes trap.notes.first, "[#{start},#{start + 5})"
  end

  # 通常のreturn中にdeferが失敗したら、その失敗が報告され(元は値の返却で失敗ではない)、残りのdeferも実行される。
  def test_failure_in_defer_after_normal_return_becomes_the_trap_and_remaining_defers_run
    work = <<~LUMA
      def work(z: Int): Int
        h = open_resource("h")
        defer do
          close_resource(h)
        end
        defer do
          ignored = 1 / z
        end
        5
      end
    LUMA
    text = defer_prog(work, "work(0)")
    result = agreed(text)
    assert result.vm.trapped?
    assert_equal text.index("1 / z"), result.vm.trap.primary_span.start_byte
    assert_empty result.vm.trap.notes
    assert_equal [1], result.vm_resources.closed
  end

  def test_second_defer_failure_attaches_to_the_first
    work = "def work(z: Int): Int\n  defer do\n    a = 1 % z\n  end\n  defer do\n    b = 2 / z\n  end\n  5\nend\n"
    text = defer_prog(work, "work(0)")
    trap = trap_of(text)
    assert_equal text.index("2 / z"), trap.primary_span.start_byte # 後に登録した方が先に実行される
    assert_equal 1, trap.notes.length
    assert_includes trap.notes.first, "(%)"
  end

  def test_failure_in_defer_during_err_propagation_is_the_trap
    work = <<~LUMA
      def bad: Result[Int, String]
        Err("e")
      end
      def work(z: Int): Result[Int, String]
        defer do
          ignored = 1 / z
        end
        v = try(bad())
        Ok(v)
      end
    LUMA
    main = "x = 0\ncase work(0)\nin Ok(v)\n  x = v\nin Err(e)\n  x = 1\nend\nx"
    trap = trap_of(defer_prog(work, main))
    assert_equal "LUMA-R001", trap.code
  end
end
