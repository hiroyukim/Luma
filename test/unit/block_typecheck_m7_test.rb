# frozen_string_literal: true

require "minitest/autorun" unless defined?(Minitest::Test)
require "block_helpers"

# Issue #23 受け入れ条件: 末尾式がブロック値、暗黙のit・番号引数なし、doブロック内のreturn/tryを拒否。
# 根拠: compiler_blueprint 3.1(スコープ: doブロックは外側の既存ローカルを参照、新しい名前はブロック内だけ、
# ブロック引数は同名を隠して警告)、3.3(doブロック内return禁止、末尾式が値)、3.6(try はdoブロック内で不許可、
# ブロック表記)、ADR 0016 第3節・第2節(T020)、ADR 0021(T041〜T044、W003)。
class BlockTypecheckM7Test < Minitest::Test
  include BlockHelpers

  def fn(body, ret: "Unit", extra: "") = with_blocks("0", "#{extra}def f(x: Int): #{ret}\n#{indent(body)}end\n")

  def indent(text) = text.lines.map { |l| "  #{l}" }.join

  # 関数 f の本体の最後の文の型付きノード。
  def last_statement(text) = check(text).children.find { |d| d.node.name == "f" }.children.first.children.last

  def test_accepts_blocks_and_types_the_call_by_the_callee_return_type
    assert check(with_blocks("total = 0\ntimes(3) do |i|\n  total = total + i\nend\ntotal"))
    check(fn("y = apply(1) do |v| v + 1 end\n"))
    assert_equal :Unit, last_statement(fn("y = apply(1) do |v| v + 1 end\n")).type # 代入は Unit
    assert_equal :Int, last_statement(fn("apply(1) do |v| v + 1 end\n", ret: "Int")).type # 呼出しの型は受ける関数の戻り型
  end

  def test_block_value_is_the_last_expression
    assert check(fn("r = apply(2) do |v|\n  w = v * 3\n  w + 1\nend\n"))
    assert_equal "LUMA-T001", error_of(fn("r = apply(2) do |v|\n  v == 1\nend\n")).code
    assert_equal "LUMA-T001", error_of(fn("times(1) do |i|\n  i\nend\n")).code # Unitが期待される
    assert_equal "LUMA-T001", error_of(fn("r = apply(2) do |v|\nend\n")).code # 空ブロックはUnit
  end

  def test_no_implicit_it_and_no_numbered_parameters
    thunk = "def thunk(block: () -> Int): Int\n  block()\nend\n"
    assert_equal "LUMA-T002", error_of(fn("r = thunk() do\n  it + 1\nend\n", extra: thunk)).code
    assert_equal "LUMA-T002", error_of(fn("r = thunk() do\n  _1 + 1\nend\n", extra: thunk)).code
    assert check(fn("r = thunk() do\n  x + 1\nend\n", extra: thunk))
    # ブロックの引数の個数は関数型と一致させる(暗黙に引数を捨てない)
    assert_equal "LUMA-T009", error_of(fn("r = apply(2) do\n  1\nend\n")).code
    assert_equal "LUMA-T009", error_of(fn("r = apply(2) do |a, b|\n  a\nend\n")).code
  end

  def test_block_params_get_the_function_type_parameters_and_cannot_repeat
    assert_equal "LUMA-T001", error_of(fn("r = apply(2) do |v|\n  v + true\nend\n")).code
    assert_equal "LUMA-T005", error_of(fn("map([1], 1) do |v|\n  v\nend\ntwo(1) do |a, a|\n  a\nend\n",
                                          extra: "def two(n: Int, b: (Int, Int) -> Int): Int\n  b(n, n)\nend\n")).code
  end

  def test_block_can_read_and_assign_outer_locals_with_the_same_type
    assert check(fn("t = 0\ntimes(2) do |i|\n  t = t + x + i\nend\n"))
    error = error_of(fn("t = 0\ntimes(2) do |i|\n  t = true\nend\n"))
    assert_equal "LUMA-T004", error.code
  end

  def test_names_created_inside_a_block_stay_inside
    assert_equal "LUMA-T002", error_of(fn("times(2) do |i|\n  inner = i\nend\ninner\n", ret: "Int")).code
    assert check(fn("times(2) do |i|\n  inner = i\nend\ninner = true\n")) # 外側では別の名前・別の型
    assert_equal "LUMA-T002", error_of(fn("times(2) do |i|\n  q = i\nend\nw = i\n")).code # 引数も外へ出ない
  end

  def test_reading_an_outer_local_that_is_not_definitely_assigned_is_t003
    text = fn("if x > 0\n  c = 1\nend\ntimes(1) do |i|\n  d = c\nend\n")
    assert_equal "LUMA-T003", error_of(text).code
  end

  def test_block_param_hides_an_outer_local_with_warning_w003
    warnings = warnings_of(fn("v = 1\ntimes(2) do |v|\n  w = v\nend\n"))
    assert_equal ["LUMA-W003"], warnings.map(&:code)
    assert_equal "v", span_text(fn("v = 1\ntimes(2) do |v|\n  w = v\nend\n"), warnings.first)
    assert_empty warnings_of(fn("times(2) do |v|\n  w = v\nend\n"))
    assert_empty warnings_of(fn("times(2) do |i|\n  w = i\nend\ntimes(2) do |i|\n  w = i\nend\n"))
  end

  def test_return_in_a_block_is_t042_with_the_return_span
    text = fn("times(2) do |i|\n  return 1\nend\n", ret: "Int")
    error = error_of(text)
    assert_equal "LUMA-T042", error.code
    assert_equal "return 1", span_text(text, error)
    assert_equal "LUMA-T042", error_of(fn("times(2) do |i|\n  if i > 0\n    return\n  end\nend\n")).code
    assert_equal "LUMA-T042", error_of(fn("times(1) do |i|\n  times(1) do |j|\n    return\n  end\nend\n")).code
  end

  def test_return_after_the_block_is_still_fine
    assert check(fn("times(2) do |i|\n  i\n  ()\nend\nreturn 1\n", ret: "Int"))
  end

  def test_try_in_a_block_is_t020_in_any_function
    text = fn("times(1) do |i|\n  y = try(Ok(1))\nend\nOk(1)\n", ret: "Result[Int, String]")
    error = error_of(text)
    assert_equal "LUMA-T020", error.code
    assert_equal "try(Ok(1))", span_text(text, error)
    assert_equal "LUMA-T020", error_of(fn("times(1) do |i|\n  y = try(Ok(1))\nend\n")).code # Resultを返さない関数でも
    assert_equal "LUMA-T020", error_of(fn("times(1) do |i|\n  if i > 0\n    y = try(Ok(1))\n  end\nend\n")).code
  end

  def test_try_outside_blocks_is_unchanged
    ok = "r: Result[Int, String] = Ok(1)\n"
    assert check(fn("#{ok}y = try(r)\nOk(y)\n", ret: "Result[Int, String]"))
    assert_equal "LUMA-T019", error_of(fn("#{ok}y = try(r)\n")).code
  end

  def test_defer_in_a_block_is_t041
    text = fn("times(1) do |i|\n  defer do\n  end\nend\n")
    error = error_of(text)
    assert_equal "LUMA-T041", error.code
    assert_equal "defer do\nend", span_text(text, error).lines.map(&:strip).join("\n")
    assert check(fn("defer do\n  times(1) do |i|\n    w = i\n  end\nend\n")) # deferの本体の中のブロックは許す
  end

  def test_return_and_try_inside_a_block_inside_a_defer_keep_the_defer_codes
    assert_equal "LUMA-T028", error_of(fn("defer do\n  times(1) do |i|\n    return\n  end\nend\n")).code
    assert_equal "LUMA-T040", error_of(fn("defer do\n  times(1) do |i|\n    y = try(Ok(1))\n  end\nend\n")).code
  end
end
