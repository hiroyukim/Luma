# frozen_string_literal: true

require "m8_helpers"
require "m8_array_programs"

# Issue #32 受け入れ条件3(配列命令の副作用分類と、dead-code・const-foldへの反映。評価順・副作用・trapの保存)。
# 根拠: compiler_blueprint 6節(may_trap/reads_state/writes_state/io)、CLAUDE.md 第7節(最適化は評価順・副作用・trapを保存する)、
# ADR 0017(範囲外はtrap。結果が未使用でも消さない)、ADR 0033 第4節。
class MIRArrayOptimizerM8Test < Minitest::Test
  include M8Helpers

  M = Luma::MIR
  Effects = Luma::MIR::Optimizer::Effects

  # 命令クラス → [may_trap, reads_state, writes_state, io, allocates]。
  EXPECTED = {
    M::NewArray => [false, false, false, false, true],
    M::ArrayGet => [true, true, false, false, false],
    M::ArrayPush => [false, false, true, false, false],
    M::ArraySet => [true, false, true, false, false]
  }.freeze

  def kinds_of(function, *klasses) = all_instructions(function).select { |i| klasses.include?(i.class) }

  def test_array_instructions_are_classified
    EXPECTED.each { |klass, flags| assert_equal flags, Effects::TABLE.fetch(klass).to_a, klass.name }
  end

  def test_only_allocation_is_removable_and_nothing_is_foldable
    assert Effects::TABLE.fetch(M::NewArray).removable?
    refute Effects::TABLE.fetch(M::ArrayGet).removable?, "範囲外でtrapしうるので、結果が未使用でも消さない"
    refute Effects::TABLE.fetch(M::ArrayPush).removable?
    refute Effects::TABLE.fetch(M::ArraySet).removable?
    EXPECTED.each_key { |klass| refute Effects::TABLE.fetch(klass).foldable?, klass.name }
  end

  def test_unused_out_of_range_read_is_kept_and_still_traps
    text = M8ArrayPrograms::TRAPS.fetch("unused out-of-range read still traps")
    function = optimized(text).program.functions.first
    assert_equal 1, kinds_of(function, M::ArrayGet).length
    assert_equal run_reference(text).trap, run_interp_of(optimized(text).program).trap
    assert_equal run_reference(text).trap, run_vm_of(optimized(text).program).trap
  end

  def test_unused_in_range_read_is_also_kept
    function = opt_function(M8ArrayPrograms::VALUES.fetch("unused index in range").first)
    assert_equal 1, kinds_of(function, M::ArrayGet).length
  end

  def test_push_and_set_are_kept_even_when_the_array_is_never_read
    function = opt_function("def main: Int\n  a = [1]\n  a.push(2)\n  a.set(0, 5)\n  7\nend\n")
    assert_equal 1, kinds_of(function, M::ArrayPush).length
    assert_equal 1, kinds_of(function, M::ArraySet).length
    assert_equal 1, kinds_of(function, M::NewArray).length, "pushの対象は使われているので、割当ても残る"
  end

  def test_unused_array_allocation_is_removed_with_a_logged_reason
    result = optimized("def main: Int\n  a = [1, 2]\n  b = [[3]]\n  7\nend\n")
    function = result.program.functions.first
    assert_empty kinds_of(function, M::NewArray)
    assert_equal 7, run_interp_of(result.program).value
    assert(result.log.any? { |e| e.pass == "dead-code" && e.reason.include?("never used") })
  end

  # 未使用の配列の要素の副作用(呼出し)と除算は、配列の割当てを消しても残る。
  def test_unused_array_keeps_the_effects_of_its_elements
    text = "def tick(xs: Array[Int]): Int\n  xs.push(1)\n  1\nend\n" \
           "def main: Int\n  log: Array[Int] = []\n  t = [tick(log), 1 / 0 + 1]\n  log[0]\nend\n"
    result = optimized(text)
    main = result.program.functions.last
    assert_equal 1, kinds_of(main, M::Call).length
    assert_includes terminators(main).map(&:class), M::Trap
    assert_equal run_reference(text).trap, run_interp_of(result.program).trap
  end

  # 評価順: 配列命令の並び(書込みと読出し)は最適化の前後で同じ相対順序のまま。
  def test_relative_order_of_array_effects_is_preserved
    text = "def main: Int\n  a = [0]\n  a.push(1)\n  x = a[0]\n  a.set(0, 9)\n  y = a[0]\n  a.push(2)\n  " \
           "y + a[2]\nend\n"
    order = ->(program) { kinds_of(program.functions.first, M::ArrayPush, M::ArraySet, M::ArrayGet).map { |i| i.class.name } }
    assert_equal order.call(ssa(text)), order.call(optimized(text).program)
    assert_equal %w[Luma::MIR::ArrayPush Luma::MIR::ArrayGet Luma::MIR::ArraySet Luma::MIR::ArrayGet
                    Luma::MIR::ArrayPush Luma::MIR::ArrayGet], order.call(optimized(text).program)
    assert_equal 11, run_interp_of(optimized(text).program).value
  end

  def test_constant_array_expressions_are_not_folded_into_consts
    function = opt_function("def main: Int\n  a = [1, 2]\n  a[0] + a[1]\nend\n")
    assert_equal 2, kinds_of(function, M::ArrayGet).length
    assert_equal 1, kinds_of(function, M::NewArray).length
  end

  def test_division_in_an_array_index_keeps_division_and_trap
    text = M8ArrayPrograms::TRAPS.fetch("division by zero before the range check")
    program = optimized(text).program
    assert_includes terminators(program.functions.first).map(&:class), M::Trap
    assert_equal run_reference(text).trap, run_interp_of(program).trap
  end

  def test_optimized_array_programs_keep_value_and_ssa_validity
    M8ArrayPrograms::VALUES.each do |name, (text, expected)|
      program = optimized(text).program
      M::Verifier.new.verify(program)
      assert_equal expected, run_interp_of(program).value, name
      assert_equal expected, run_vm_of(program).value, name
    end
  end
end
