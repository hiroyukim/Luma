# frozen_string_literal: true

require "minitest/autorun" unless defined?(Minitest::Test)
require "defer_helpers"

# Issue #17(全経路(return・Err伝播・trap・通常終了)での実行順と資源のclose)。受け入れ条件: 逆順実行、return・Err伝播・trapの全経路、defer中の追加失敗は元の失敗に付加、
# 資源(Host経由の偽I/O)が全経路でclose。参照評価器とVM(通常・GC stress)の値・trap・close順が一致する。
# 根拠: compiler_blueprint 3.4(deferは関数終了時に逆順。return・Err伝播・trap。defer中の追加失敗は元の失敗に付加)、
# 12節 M6、ADR 0020。
class DeferPathsM6Test < Minitest::Test
  include DeferHelpers

  OUTER_CASE = "log: Array[Int] = []\ncode = 0\ncase outer(log, FAIL)\nin Ok(v)\n  code = v\n" \
               "in Err(e)\n  code = 100\nend\n"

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

  # 受け入れ条件1: 関数終了時に逆順で実行する(登録は 1, 2。実行は 2, 1。本体の後)。
  def test_runs_in_reverse_order_after_the_body
    main = "log: Array[Int] = []\nr = work(log)\nr * 1000 + log[0] * 100 + log[1] * 10 + log[2]"
    assert_equal 10_021, value_of(defer_prog(ORDER, main)) # 本体の log.push(0)、defer 2、defer 1
  end

  # 受け入れ条件2: return の経路。早期returnでも、通常の末尾式でも実行される。
  def test_runs_on_early_return_and_on_normal_return
    main = "log: Array[Int] = []\na = work(log, true)\nb = work(log, false)\n" \
           "a * 10000 + b * 1000 + log[0] * 100 + log[1] * 10 + log[2]"
    assert_equal 56_717, value_of(defer_prog(EARLY_RETURN, main)) # log = [7, 1, 7]
  end

  # 受け入れ条件2: Err伝播(try)の経路。内側・外側の順に、各関数の終了時に実行される。
  def test_runs_on_err_propagation_through_try
    main = "#{OUTER_CASE.sub('FAIL', 'true')}code * 100 + log[0] * 10 + log[1]"
    assert_equal 10_012, value_of(defer_prog(ERR_PATH, main)) # inner(1) の後に outer(2)。log.push(3) は実行されない
  end

  def test_runs_on_ok_path_of_a_try_function
    main = "#{OUTER_CASE.sub('FAIL', 'false')}code * 10000 + log[0] * 1000 + log[1] * 100 + log[2] * 10"
    assert_equal 21_320, value_of(defer_prog(ERR_PATH, main)) # log = [1, 3, 2]
  end

  # 受け入れ条件2: trapの経路。原因のtrapが報告され、登録済みのdeferは逆順に実行される。
  def test_runs_on_trap_and_reports_the_original_trap
    text = defer_prog(TWO_RESOURCES, "work(0)")
    result = agreed(text)
    assert result.vm.trapped?
    assert_equal "LUMA-R001", result.vm.trap.code
    assert_equal text.index("10 / z"), result.vm.trap.primary_span.start_byte
    assert_empty result.vm.trap.notes
  end

  # 受け入れ条件4: 資源が全経路でclose(ハンドル1=a、2=b。bが先)。
  def test_resources_are_closed_on_every_path
    trap = agreed(defer_prog(TWO_RESOURCES, "work(0)"))
    assert_equal [2, 1], trap.vm_resources.closed
    assert_empty trap.vm_resources.open_handles
    normal = agreed(defer_prog(TWO_RESOURCES, "work(5)"))
    assert_equal 2, normal.vm.value
    assert_equal [2, 1], normal.vm_resources.closed
    assert_empty normal.vm_resources.open_handles
  end

  def test_resources_closed_on_early_return
    early = <<~LUMA
      def work(early: Bool): Int
        h = open_resource("f")
        defer do
          close_resource(h)
        end
        if early
          return 1
        end
        2
      end
    LUMA
    result = agreed(defer_prog(early, "work(true) * 10 + work(false)"))
    assert_equal 12, result.vm.value
    assert_equal [1, 2], result.vm_resources.closed
    assert_empty result.vm_resources.open_handles
  end

  def test_resources_closed_on_err_propagation
    err = <<~LUMA
      def read(h: Int): Result[Int, String]
        Err("read failed")
      end
      def load: Result[Int, String]
        h = open_resource("data")
        defer do
          close_resource(h)
        end
        v = try(read(h))
        Ok(v)
      end
    LUMA
    main = "x = 0\ncase load()\nin Ok(v)\n  x = v\nin Err(e)\n  x = 7\nend\nx"
    result = agreed(defer_prog(err, main))
    assert_equal 7, result.vm.value
    assert_equal [1], result.vm_resources.closed
  end

  def test_main_defers_run_after_the_result_is_computed
    text = "def main: Int\n  h = open_resource(\"m\")\n  defer do\n    close_resource(h)\n  end\n  h + 41\nend\n"
    result = agreed(text)
    assert_equal 42, result.vm.value
    assert_equal [1], result.vm_resources.closed
  end
end
