# frozen_string_literal: true

require "stringio"
require "m4_helpers"

# Issue #13 受け入れ条件3: フレームと戻り先、再帰、再帰上限R002。根拠: compiler_blueprint 5節、ADR 0008-6、ADR 0011。
class VMM4Test < Minitest::Test
  include M4Helpers

  # 左から右の評価順: 左オペランドのtrapが先、関数の引数も左から。
  def test_evaluation_order_left_to_right
    text = "def f(a: Int, b: Int): Int\n  a\nend\ndef main: Int\n  f(1 / 0, 2 % 0)\nend\n"
    result = run_vm(text)
    assert_equal "LUMA-R001", result.trap.code
    assert_equal text.index("1 / 0"), result.trap.primary_span.start_byte
  end

  def test_short_circuit_evaluates_right_when_needed
    assert_equal "LUMA-R001", run_vm("true && (1 / 0 == 0)").trap.code
    assert_equal "LUMA-R001", run_vm("false || (1 / 0 == 0)").trap.code
    assert_equal true, run_vm("true && (1 == 1)").value
    assert_equal false, run_vm("false || (1 == 2)").value
  end

  def test_main_returns_value_with_locals_and_assignment
    assert_equal 7, run_vm(main_of("a = 3\nb: Int = 4\na = a + b\na")).value
  end

  def test_while_loop
    assert_equal 45, run_vm(main_of("i = 0\ns = 0\nwhile i < 10\n  s = s + i\n  i = i + 1\nend\ns")).value
  end

  def test_if_elsif_else_as_value
    body = "x = 5\nif x < 3\n  1\nelsif x < 10\n  2\nelse\n  3\nend"
    assert_equal 2, run_vm(main_of(body)).value
  end

  def test_if_without_else_is_unit_statement
    assert_equal 1, run_vm(main_of("x = 0\nif true\n  x = 1\nend\nx")).value
    assert_equal 0, run_vm(main_of("x = 0\nif false\n  x = 1\nend\nx")).value
  end

  def test_early_return_in_nested_blocks
    body = "i = 0\nwhile true\n  i = i + 1\n  if i * i > 50\n    return i\n  end\nend\n0"
    assert_equal 8, run_vm(main_of(body)).value
  end

  def test_recursion_factorial
    text = "def fact(n: Int): Int\n  if n <= 1\n    1\n  else\n    n * fact(n - 1)\n  end\nend\n" \
           "def main: Int\n  fact(20)\nend\n"
    assert_equal 2_432_902_008_176_640_000, run_vm(text).value
  end

  def test_unit_function_value_and_call_as_statement
    text = "def noop: Unit\n  ()\nend\ndef main: Int\n  noop()\n  5\nend\n"
    assert_equal 5, run_vm(text).value
  end

  def test_trap_inside_function_reports_its_span
    text = "def f(d: Int): Int\n  10 / d\nend\ndef main: Int\n  f(0)\nend\n"
    result = run_vm(text)
    assert_equal "LUMA-R001", result.trap.code
    assert_equal text.index("10 / d"), result.trap.primary_span.start_byte
  end

  def test_recursion_at_limit_succeeds
    assert_equal 0, run_vm(chain(998)).value # main + down x 999 = 1000フレーム
  end

  def test_recursion_over_limit_traps_with_r002_at_call_span
    text = chain(999)
    result = run_vm(text)
    assert_equal "LUMA-R002", result.trap.code
    start = text.index("down(n - 1)")
    assert_equal [start, start + "down(n - 1)".length], [result.trap.primary_span.start_byte,
                                                         result.trap.primary_span.end_byte]
  end

  def test_unbounded_recursion_traps_instead_of_crashing
    text = "def f(n: Int): Int\n  f(n + 1)\nend\ndef main: Int\n  f(0)\nend\n"
    assert_equal "LUMA-R002", run_vm(text).trap.code
  end

  def test_stack_trace_shows_frames
    trace = StringIO.new
    run_vm("def sq(x: Int): Int\n  x * x\nend\ndef main: Int\n  sq(3)\nend\n", trace: trace)
    assert_trace_line(trace, /CALL.*-> main/)
    assert_trace_line(trace, /CALL.*-> sq/)
    assert_trace_line(trace, /MUL.*@sq/)
    assert_trace_line(trace, /RETURN.*@sq/)
  end

  def test_vm_result_has_no_ruby_exception_on_trap_in_loop
    body = "i = 0\nwhile i < 5\n  x = 10 / (3 - i)\n  i = i + 1\nend\ni"
    assert_equal "LUMA-R001", run_vm(main_of(body)).trap.code
  end

  private

  def assert_trace_line(trace, pattern)
    assert(trace.string.lines.any? { |line| line.match?(pattern) }, "no trace line matches #{pattern}")
  end
end
