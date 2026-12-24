# frozen_string_literal: true

require "m8_helpers"
require "m8_struct_programs"

# Issue #33 受け入れ条件3(構造体命令の副作用分類と、dead-code・const-foldへの反映。評価順・副作用・trapの保存)。
# 根拠: compiler_blueprint 6節(may_trap/reads_state/writes_state/io)、CLAUDE.md 第7節(最適化は評価順・副作用・trapを保存する)、
# ADR 0013(不変・フィールドの更新手段なし)、ADR 0035 第4節。
class MIRStructOptimizerM8Test < Minitest::Test
  include M8Helpers

  M = Luma::MIR
  Effects = Luma::MIR::Optimizer::Effects
  P = M8StructPrograms::POINT

  # 命令クラス → [may_trap, reads_state, writes_state, io, allocates]。
  EXPECTED = {
    M::NewStruct => [false, false, false, false, true],
    M::FieldGet => [false, true, false, false, false]
  }.freeze

  def kinds_of(function, *klasses) = all_instructions(function).select { |i| klasses.include?(i.class) }

  def test_struct_instructions_are_classified
    EXPECTED.each { |klass, flags| assert_equal flags, Effects::TABLE.fetch(klass).to_a, klass.name }
    EXPECTED.each_key { |klass| refute Effects::TABLE.fetch(klass).foldable?, klass.name }
  end

  def test_struct_instructions_never_write_state_or_do_io
    EXPECTED.each_key do |klass|
      effect = Effects::TABLE.fetch(klass)
      refute effect.writes_state || effect.io || effect.may_trap, klass.name
    end
  end

  def test_unused_struct_allocation_and_field_read_are_removable_with_a_logged_reason
    result = optimized("#{P}def main: Int\n  p = P.new(x: 1, y: 2)\n  z = p.y\n  7\nend\n")
    function = result.program.functions.first
    assert_empty kinds_of(function, M::NewStruct, M::FieldGet)
    assert_equal 7, run_interp_of(result.program).value
    assert(result.log.any? { |e| e.pass == "dead-code" && e.reason.include?("never used") })
  end

  def test_a_used_struct_keeps_its_allocation_and_reads
    function = opt_function("#{P}def main: Int\n  p = P.new(x: 1, y: 2)\n  p.x + p.y\nend\n")
    assert_equal 1, kinds_of(function, M::NewStruct).length
    assert_equal 2, kinds_of(function, M::FieldGet).length
  end

  def test_constant_struct_field_reads_are_not_folded
    function = opt_function("#{P}def main: Int\n  P.new(x: 4, y: 5).y\nend\n")
    assert_equal 1, kinds_of(function, M::FieldGet).length
    assert_equal 1, kinds_of(function, M::NewStruct).length
  end

  # 未使用の構造体の初期値の副作用(呼出し)とtrap(除算)は、構造体の割当てと読みを消しても残る。
  def test_unused_struct_keeps_the_effects_and_traps_of_its_fields
    text = "#{M8StructPrograms::TICK}#{P}def main: Int\n  log: Array[Int] = []\n  z = 0\n  " \
           "p = P.new(x: tick(log, 1), y: 2 / z)\n  log[0]\nend\n"
    result = optimized(text)
    main = result.program.functions.last
    assert_equal 1, kinds_of(main, M::Call).length
    assert_includes terminators(main).map(&:class), M::Trap
    assert_empty kinds_of(main, M::NewStruct)
    assert_equal run_reference(text).trap, run_interp_of(result.program).trap
    assert_equal run_reference(text).trap, run_vm_of(result.program).trap
  end

  def test_unused_field_read_of_a_trapping_division_value_keeps_the_trap
    text = M8StructPrograms::TRAPS.fetch("unused division by zero field still traps")
    result = optimized(text)
    assert_equal run_reference(text).trap, run_interp_of(result.program).trap
    assert_equal run_reference(text).trap, run_vm_of(result.program).trap
  end

  # 評価順: フィールド値の計算(呼出し)の並びは、最適化の前後で同じ相対順序。
  def test_relative_order_of_field_effects_is_preserved
    text = "#{M8StructPrograms::TICK}#{P}def main: Int\n  log: Array[Int] = []\n  " \
           "p = P.new(x: tick(log, 1), y: tick(log, 2))\n  q = P.new(x: tick(log, 3), y: p.y)\n  " \
           "log[0] * 100 + log[1] * 10 + log[2] + q.y * 0\nend\n"
    order = ->(program) { kinds_of(program.functions.last, M::Call, M::NewStruct).map { |i| i.class.name } }
    assert_equal order.call(ssa(text)), order.call(optimized(text).program)
    assert_equal 123, run_interp_of(optimized(text).program).value
  end

  def test_optimized_struct_programs_keep_value_and_ssa_validity
    M8StructPrograms::VALUES.each do |name, (text, expected)|
      program = optimized(text).program
      M::Verifier.new.verify(program)
      assert_equal expected, run_interp_of(program).value, name
      assert_equal expected, run_vm_of(program).value, name
    end
  end
end
