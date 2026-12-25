# frozen_string_literal: true

require "m8_defer_helpers"

# Issue #39 受け入れ条件2(defer中の追加失敗の付加、呼出しをまたぐ巻き戻し、再帰上限、資源窓口のtrap)。
# 根拠: ADR 0020 3・4(追加失敗は元の失敗に付加、巻き戻しの順序、R002・R005)、compiler_blueprint 3.4・7節・12節 M6・M8、ADR 0048。
# 参照評価器・AST経路VM・MIR VM・MIRインタプリタ・SSA・最適化で、値・trap(notes込み)・資源のclose順が一致する。
class MIRDeferFailureM8Test < Minitest::Test
  include M8DeferHelpers

  # ADR 0020 3: defer中の追加失敗は元のtrapの notes に付加する(主診断は変えない)。
  def test_failure_in_defer_is_attached_to_the_original_trap
    work = "def work(z: Int): Int\n  defer do\n    ignored = 1 % z\n  end\n  10 / z\nend\n"
    text = defer_prog(work, "work(0)")
    trap = defer_trap(text)
    assert_equal "LUMA-R001", trap.code
    assert_equal text.index("10 / z"), trap.primary_span.start_byte
    assert_equal 1, trap.notes.length
    start = text.index("1 % z")
    assert_includes trap.notes.first, "[#{start},#{start + 5})"
  end

  # 元がtrapでない(値のreturn)なら、最初に失敗したdeferのtrapが主になり、残りのdeferも実行される。
  def test_failure_in_defer_after_a_normal_return_becomes_the_trap_and_remaining_defers_run
    work = "def work(z: Int): Int\n  h = open_resource(\"h\")\n  defer do\n    close_resource(h)\n  end\n  " \
           "defer do\n    ignored = 1 / z\n  end\n  5\nend\n"
    text = defer_prog(work, "work(0)")
    reference = assert_defer_agrees(text)
    assert_equal text.index("1 / z"), reference.result.trap.primary_span.start_byte
    assert_equal [1], reference.resources.closed
  end

  def test_second_defer_failure_attaches_to_the_first
    work = "def work(z: Int): Int\n  defer do\n    a = 1 % z\n  end\n  defer do\n    b = 2 / z\n  end\n  5\nend\n"
    text = defer_prog(work, "work(0)")
    trap = defer_trap(text)
    assert_equal text.index("2 / z"), trap.primary_span.start_byte
    assert_equal 1, trap.notes.length
  end

  def test_failure_in_defer_during_err_propagation_is_the_trap
    work = "def bad: Result[Int, String]\n  Err(\"e\")\nend\n" \
           "def work(z: Int): Result[Int, String]\n  defer do\n    ignored = 1 / z\n  end\n  " \
           "v = try(bad())\n  Ok(v)\nend\n"
    main = "x = 0\ncase work(0)\nin Ok(v)\n  x = v\nin Err(e)\n  x = 1\nend\nx"
    assert_equal "LUMA-R001", defer_trap(defer_prog(work, main)).code
  end

  # 呼出しをまたぐ巻き戻し: 内側 → 外側の順に、各フレームのdeferを実行してから報告する。
  def test_trap_unwinds_every_caller_frame_innermost_first
    functions = "def inner(z: Int): Int\n  h = open_resource(\"inner\")\n  defer do\n    close_resource(h)\n  end\n  " \
                "10 / z\nend\ndef outer(z: Int): Int\n  h = open_resource(\"outer\")\n  defer do\n    " \
                "close_resource(h)\n  end\n  inner(z) + 1\nend\n"
    reference = assert_defer_agrees(defer_prog(functions, "outer(0)"))
    assert_equal [2, 1], reference.resources.closed
  end

  def test_failure_in_a_function_called_from_a_defer_unwinds_that_function_and_attaches
    functions = "def cleanup(z: Int): Unit\n  h = open_resource(\"cleanup\")\n  defer do\n    " \
                "close_resource(h)\n  end\n  ignored = 1 / z\nend\n" \
                "def work(z: Int): Int\n  defer do\n    cleanup(z)\n  end\n  10 / z\nend\n"
    text = defer_prog(functions, "work(0)")
    reference = assert_defer_agrees(text)
    assert_equal 1, reference.result.trap.notes.length
    assert_equal [1], reference.resources.closed
  end

  def test_trap_before_registration_does_not_run_the_defer
    work = "def work(z: Int): Int\n  a = 1 / z\n  defer do\n    close_resource(1)\n  end\n  a\nend\n"
    reference = assert_defer_agrees(defer_prog(work, "work(0)"))
    assert_empty reference.resources.closed
  end

  def test_recursion_overflow_still_runs_all_registered_defers
    work = "def deep(n: Int): Int\n  h = open_resource(\"d\")\n  defer do\n    close_resource(h)\n  end\n  " \
           "deep(n + 1)\nend\n"
    reference = assert_defer_agrees(defer_prog(work, "deep(0)"))
    assert_equal "LUMA-R002", reference.result.trap.code
    assert_empty reference.resources.open_handles
    assert_operator reference.resources.closed.length, :>, 100
  end

  # Hostの資源の窓口: 開いていないハンドルのcloseは LUMA-R005 (Spanは呼出し)。
  def test_closing_an_unknown_handle_traps_r005_at_the_call
    text = defer_prog("", "close_resource(99)\n0")
    trap = defer_trap(text)
    assert_equal "LUMA-R005", trap.code
    assert_equal text.index("close_resource(99)"), trap.primary_span.start_byte
  end

  def test_double_close_is_r005
    text = defer_prog("", "h = open_resource(\"x\")\nclose_resource(h)\nclose_resource(h)\n0")
    assert_equal "LUMA-R005", defer_trap(text).code
  end
end
