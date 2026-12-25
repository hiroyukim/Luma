# frozen_string_literal: true

require "m8_defer_helpers"
require "m8_defer_programs"

# Issue #39 受け入れ条件1・2(LIFO実行、return・分岐・ループ・trap・Err伝播の全経路で実行される差分テスト)。
# 根拠: compiler_blueprint 7節(明示的close/defer)・12節 M6・M8、ADR 0020(登録は実行時・写し・逆順・追加失敗は元の失敗に付加・
# 巻き戻し)、ADR 0048。参照評価器・AST経路VM・MIR VM・MIRインタプリタ・SSA・最適化で、値・trap(notes込み)・資源のclose順が一致する。
# ランダムは固定seed。ランダム比較は正しさの証明ではない。
class MIRDeferDifferentialM8Test < Minitest::Test
  include M8DeferHelpers

  M8DeferPrograms::VALUES.each do |name, (text, expected)|
    define_method("test_value_agrees_#{name.tr(' ', '_')}") { assert_equal expected, defer_value(text) }
  end

  # 受け入れ条件1(ADR 0020): 逆順。受け入れ条件2: return(早期・通常)。
  def test_reverse_order_after_the_body
    main = "log: Array[Int] = []\nr = work(log)\nr * 1000 + log[0] * 100 + log[1] * 10 + log[2]"
    assert_equal 10_021, defer_value(defer_prog(ORDER, main))
  end

  def test_early_return_and_normal_return
    main = "log: Array[Int] = []\na = work(log, true)\nb = work(log, false)\n" \
           "a * 10000 + b * 1000 + log[0] * 100 + log[1] * 10 + log[2]"
    assert_equal 56_717, defer_value(defer_prog(EARLY_RETURN, main))
  end

  OUTER_CASE = "log: Array[Int] = []\ncode = 0\ncase outer(log, FAIL)\nin Ok(v)\n  code = v\n" \
               "in Err(e)\n  code = 100\nend\n"

  # 受け入れ条件2: Err伝播(try)。内側・外側の順に、各関数の終了時に実行され、log.push(3) は実行されない。
  def test_err_propagation_through_try_runs_defers_of_both_frames
    main = "#{OUTER_CASE.sub('FAIL', 'true')}code * 100 + log[0] * 10 + log[1]"
    assert_equal 10_012, defer_value(defer_prog(ERR_PATH, main))
  end

  def test_ok_path_of_a_try_function
    main = "#{OUTER_CASE.sub('FAIL', 'false')}code * 10000 + log[0] * 1000 + log[1] * 100 + log[2] * 10"
    assert_equal 21_320, defer_value(defer_prog(ERR_PATH, main))
  end

  # 受け入れ条件2: trap。原因のtrapが報告され、登録済みのdeferは逆順に実行される(資源のclose順 [2, 1])。
  def test_trap_runs_registered_defers_and_reports_the_original_trap
    text = defer_prog(TWO_RESOURCES, "work(0)")
    reference = assert_defer_agrees(text)
    trap = reference.result.trap
    assert_equal "LUMA-R001", trap.code
    assert_equal text.index("10 / z"), trap.primary_span.start_byte
    assert_empty trap.notes
    assert_equal [2, 1], reference.resources.closed
    assert_empty reference.resources.open_handles
  end

  def test_normal_exit_closes_resources_in_reverse
    reference = assert_defer_agrees(defer_prog(TWO_RESOURCES, "work(5)"))
    assert_equal 2, reference.result.value
    assert_equal [2, 1], reference.resources.closed
  end

  def test_main_defers_run_after_the_result_is_computed
    text = "def main: Int\n  h = open_resource(\"m\")\n  defer do\n    close_resource(h)\n  end\n  h + 41\nend\n"
    reference = assert_defer_agrees(text)
    assert_equal 42, reference.result.value
    assert_equal [1], reference.resources.closed
  end

  def test_resources_closed_on_early_return
    early = "def work(early: Bool): Int\n  h = open_resource(\"f\")\n  defer do\n    close_resource(h)\n  end\n  " \
            "if early\n    return 1\n  end\n  2\nend\n"
    reference = assert_defer_agrees(defer_prog(early, "work(true) * 10 + work(false)"))
    assert_equal 12, reference.result.value
    assert_equal [1, 2], reference.resources.closed
  end

  def test_resources_closed_on_err_propagation
    err = "def read(h: Int): Result[Int, String]\n  Err(\"read failed\")\nend\n" \
          "def load: Result[Int, String]\n  h = open_resource(\"data\")\n  defer do\n    close_resource(h)\n  end\n  " \
          "v = try(read(h))\n  Ok(v)\nend\n"
    main = "x = 0\ncase load()\nin Ok(v)\n  x = v\nin Err(e)\n  x = 7\nend\nx"
    reference = assert_defer_agrees(defer_prog(err, main))
    assert_equal 7, reference.result.value
    assert_equal [1], reference.resources.closed
  end

  def test_random_defer_programs_fixed_seed
    rng = Random.new(20_261_239)
    results = Array.new(60) { assert_defer_agrees(M8DeferPrograms::Random.program(rng)).result }
    assert_operator results.count(&:trapped?), :>, 0, "trapする例も含まれる"
    assert_operator results.count { |result| !result.trapped? }, :>, 0, "正常に終わる例も含まれる"
  end
end
