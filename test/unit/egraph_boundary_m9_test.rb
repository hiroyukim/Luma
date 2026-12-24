# frozen_string_literal: true

require_relative "egraph_pass_helpers"

# Issue #29 受け入れ条件2(領域境界: 除算・剰余・呼出しを領域に入れず、評価順・副作用・trapを保存する)。
# 根拠: compiler_blueprint 6節、CLAUDE.md 第7節(未使用の除算を無条件に削除しない)、ADR 0031。
class EGraphBoundaryM9Test < Minitest::Test
  include EGraphPassHelpers

  # --- 領域境界: 除算・剰余・呼出しは領域に入れない。評価順・副作用・trapを保存する(受け入れ条件2) ---
  def test_division_stays_and_its_operands_are_simplified_on_both_sides
    text = program_of("(x + 0) / (y * 1)")
    function = egraph_function(text)
    assert_equal [:div], ops(function)
    div = binaries(function).first
    params = all_instructions(function).grep(M::Param).map(&:dest)
    assert_equal params, [div.left, div.right]
    assert(function.blocks.any? { |b| b.terminator.is_a?(M::Trap) }, "0除算のtrapへの辺が残る")
    assert_same_value(text)
  end

  def test_division_by_zero_still_traps_with_the_same_diagnostic
    text = program_of("(x + 0) / (y * 1)", "x: Int, y: Int", "5, 0")
    reference = run_reference(text).trap
    program = egraphed(text).program
    assert_equal reference, run_interp_of(program).trap
    assert_equal reference, run_vm_of(program).trap
    assert_equal "LUMA-R001", reference.code
  end

  def test_unused_division_is_not_removed
    text = "def f(a: Int, b: Int): Int\n  unused = (a + 0) / b\n  a * 1\nend\ndef main: Int\n  f(1, 0)\nend\n"
    function = egraph_function(text)
    assert_includes ops(function), :div
    assert_equal run_reference(text).trap, run_interp_of(egraphed(text).program).trap
  end

  def test_region_does_not_cross_a_division
    # d は除算の結果(領域の葉)。d * 1 は畳めるが、除算そのものは残り、順序も保たれる。
    text = program_of("d = x / y\nd * 1 + (x + 0)")
    function = egraph_function(text)
    assert_equal %i[div add], ops(function)
    assert_same_value(text)
  end

  def test_non_region_instructions_keep_their_order
    text = <<~LUMA
      def g(n: Int): Int
        n + 0
      end
      def f(x: Int, y: Int): Int
        a = g(x * 1)
        q = y / (x + 1)
        b = g(a + 0)
        a + b * 1 + q
      end
      def main: Int
        f(5, 3)
      end
    LUMA
    assert_equal skeleton(opt_function(text, "f")), skeleton(egraph_function(text))
    assert_same_value(text)
  end

  # 領域の命令(Int定数・加減乗)を除いた命令列。Call・Param・除算・比較の並びが変わらないことを見る。
  def skeleton(function)
    rest = all_instructions(function).reject do |i|
      i.is_a?(M::Const) || (i.is_a?(M::Binary) && %i[add sub mul].include?(i.op))
    end
    rest.map { |i| [i.class, i.respond_to?(:op) ? i.op : nil] }
  end
end
