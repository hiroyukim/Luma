# frozen_string_literal: true

require "minitest/autorun" unless defined?(Minitest::Test)
require "block_helpers"

# Issue #23: 関数型はブロック引数の位置だけ(第2級)、ブロックの受け渡し、Array#each。
# 根拠: compiler_blueprint 3.6(ブロックは直前の呼出しに結びつく、`items.each do |item| ... end`、ブロックを値として
# 保存する構文は含めない)、ADR 0016 第3節(末尾の関数型の仮引数、呼出し側の引数は1つ少ない、関数型はブロック引数の位置だけ)、
# ADR 0021(T043 関数型の誤用、T044 ブロックの有無の不一致、T009 個数、T001 型)。
class BlockFunctionTypesM7Test < Minitest::Test
  include BlockHelpers

  def fn(body, ret: "Unit", extra: "") = with_blocks("0", "#{extra}def f(x: Int): #{ret}\n#{indent(body)}end\n")

  def indent(text) = text.lines.map { |l| "  #{l}" }.join

  # 関数 f の本体の最後の文の型付きノード。
  def last_statement(text) = check(text).children.find { |d| d.node.name == "f" }.children.first.children.last

  def test_function_types_only_as_the_last_parameter
    assert_equal "LUMA-T043", error_of(with_blocks("0", "def g(b: (Int) -> Int, n: Int): Int\n  n\nend\n")).code
    assert_equal "LUMA-T043", error_of(with_blocks("0", "def g(n: Int): (Int) -> Int\n  n\nend\n")).code
    assert_equal "LUMA-T043", error_of(fn("v: (Int) -> Int = 1\n")).code
    assert_equal "LUMA-T043", error_of(with_blocks("0", "struct S\n  b: (Int) -> Int\nend\n")).code
    assert_equal "LUMA-T043", error_of(fn("v: Array[(Int) -> Int] = []\n")).code
    assert_equal "LUMA-T043",
                 error_of(with_blocks("0", "def g(a: (Int) -> Int, b: (Int) -> Int): Int\n  1\nend\n")).code
  end

  def test_a_block_parameter_can_only_be_called
    base = "def g(n: Int, b: (Int) -> Int): Int\n"
    assert_equal "LUMA-T043", error_of(with_blocks("0", "#{base}  v = b\n  1\nend\n")).code
    assert_equal "LUMA-T043", error_of(with_blocks("0", "#{base}  h(b)\nend\ndef h(c: Int): Int\n  c\nend\n")).code
    assert_equal "LUMA-T043", error_of(with_blocks("0", "#{base}  b = 1\n  1\nend\n")).code
    assert_equal "LUMA-T043", error_of(with_blocks("0", "#{base}  b\nend\n")).code
    assert check(with_blocks("0", "#{base}  b(n)\nend\n"))
  end

  def test_block_call_arguments_and_result_are_typed
    base = "def g(n: Int, b: (Int, Bool) -> Int): Int\n"
    assert_equal "LUMA-T009", error_of(with_blocks("0", "#{base}  b(n)\nend\n")).code
    assert_equal "LUMA-T001", error_of(with_blocks("0", "#{base}  b(n, n)\nend\n")).code
    assert_equal "LUMA-T001", error_of(with_blocks("0", "#{base}  b(n, true) + true\nend\n")).code
  end

  def test_a_block_goes_only_to_a_function_that_takes_one
    assert_equal "LUMA-T044", error_of(fn("inc(1) do |v| v end\n")).code
    assert_equal "LUMA-T044", error_of(fn("r = apply(1)\n")).code # ブロックが要る
    assert_equal "LUMA-T044", error_of(fn("Some(1) do |v| v end\n")).code
    assert_equal "LUMA-T044", error_of(fn("xs = [1]\nxs.push(1) do |v| v end\n")).code
    assert_equal "LUMA-T044", error_of(fn("xs = [1]\nxs.each()\n")).code
    assert_equal "LUMA-T044", error_of(with_blocks("0", "def g(b: (Int) -> Int): Int\n  b(1) do |v| v end\nend\n")).code
  end

  def test_the_argument_count_excludes_the_block
    assert_equal "LUMA-T009", error_of(fn("apply(1, 2) do |v| v end\n")).code
    assert_equal "LUMA-T009", error_of(fn("apply() do |v| v end\n")).code
  end

  def test_each_on_arrays_binds_the_element_and_needs_a_unit_body
    assert check(fn("xs = [1, 2]\nt = 0\nxs.each do |item|\n  t = t + item\nend\n"))
    assert_equal "LUMA-T001", error_of(fn("xs = [1, 2]\nxs.each do |item|\n  item + true\nend\n")).code
    assert_equal "LUMA-T001", error_of(fn("xs = [1, 2]\nxs.each do |item|\n  item\nend\n")).code
    assert_equal "LUMA-T009", error_of(fn("xs = [1, 2]\nxs.each do |a, b|\n  ()\nend\n")).code
    assert_equal :Unit, last_statement(fn("xs = [1]\nxs.each do |item|\n  ()\nend\n")).type
    assert_equal "LUMA-T001", error_of(fn("n = 1\nn.each do |item|\n  ()\nend\n")).code # 配列だけ
  end

  def test_block_values_flow_through_a_nested_call_in_f_of_g
    assert check(fn("r = apply(inc(1)) do |v| v end\n"))
  end

  def test_fn_is_a_reserved_type_name
    assert_equal "LUMA-T005", error_of("struct Fn\n  a: Int\nend\n#{main_of('0')}").code
  end

  def test_types_helpers_build_and_split_function_types
    type = Luma::Types.function_of(%i[Int Array[Int]], :Unit)
    assert_equal :"Fn[Int,Array[Int],Unit]", type
    assert Luma::Types.function?(type)
    assert_equal %i[Int Array[Int]], Luma::Types.function_params(type)
    assert_equal :Unit, Luma::Types.function_return(type)
    refute Luma::Types.function?(:"Array[Int]")
    assert_equal [], Luma::Types.function_params(Luma::Types.function_of([], :Int))
  end
end
