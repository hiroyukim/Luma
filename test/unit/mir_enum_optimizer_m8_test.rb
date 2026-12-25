# frozen_string_literal: true

require "m8_enum_ir_helpers"
require "m8_enum_programs"

# Issue #34 受け入れ条件3(列挙型命令の副作用分類と、dead-code・const-foldへの反映。評価順・副作用・trapの保存)。
# 根拠: compiler_blueprint 6節(may_trap/reads_state/writes_state/io)、CLAUDE.md 第7節(最適化は評価順・副作用・trapを保存する)、
# ADR 0018(VariantFieldは別の変種に対しtrap R004)、ADR 0039 第4節・ADR 0040。
class MIREnumOptimizerM8Test < Minitest::Test
  include SSAVerifierHelpers
  include M8EnumIRHelpers

  Effects = Luma::MIR::Optimizer::Effects
  SHAPE = M8EnumPrograms::SHAPE
  TICK = M8EnumPrograms::TICK

  # 命令クラス → [may_trap, reads_state, writes_state, io, allocates]。
  EXPECTED = {
    M::NewVariant => [false, false, false, false, true],
    M::IsVariant => [false, true, false, false, false],
    M::VariantField => [true, true, false, false, false]
  }.freeze

  def kinds_of(function, *klasses) = all_instructions(function).select { |i| klasses.include?(i.class) }

  def test_enum_instructions_are_classified
    EXPECTED.each { |klass, flags| assert_equal flags, Effects::TABLE.fetch(klass).to_a, klass.name }
    EXPECTED.each_key do |klass|
      effect = Effects::TABLE.fetch(klass)
      refute effect.foldable? || effect.writes_state || effect.io, klass.name
    end
  end

  def test_variant_field_is_not_removable_because_it_may_trap_but_the_others_are
    removable = [M::VariantField, M::NewVariant, M::IsVariant].map { |klass| Effects::TABLE.fetch(klass).removable? }
    assert_equal [false, true, true], removable
  end

  def test_unused_allocation_is_removed_with_a_logged_reason
    result = optimized("#{SHAPE}def main: Int\n  s = Rect(1, 2)\n  7\nend\n")
    function = result.program.functions.first
    assert_empty kinds_of(function, M::NewVariant)
    assert_equal 7, run_interp_of(result.program).value
    assert(result.log.any? { |e| e.pass == "dead-code" && e.reason.include?("never used") })
  end

  def test_unused_variant_test_and_allocation_are_removed_in_hand_built_mir
    prog = program([block(0, [const(0), new_variant(1, 0, [0]), variant_test(2, 1, 0), const(3)], ret(3))])
    function = Luma::MIR::Optimizer.new.optimize(prog).program.functions.first
    assert_empty kinds_of(function, M::IsVariant, M::NewVariant)
  end

  def test_unused_variant_field_read_is_kept_in_hand_built_mir
    prog = program([block(0, [const(0), new_variant(1, 0, [0]), variant_field(2, 1, 0, 0), const(3)], ret(3))])
    function = Luma::MIR::Optimizer.new.optimize(prog).program.functions.first
    assert_equal 1, kinds_of(function, M::VariantField).length
    assert_equal 1, kinds_of(function, M::NewVariant).length, "取出しが読む割当ては消さない"
  end

  def test_a_used_enum_keeps_its_allocation_tests_and_reads
    text = "#{SHAPE}#{M8EnumPrograms::AREA}def main: Int\n  area(Rect(1, 2))\nend\n"
    area = opt_function(text, "area")
    assert_equal 2, kinds_of(area, M::IsVariant).length
    assert_equal 3, kinds_of(area, M::VariantField).length
    assert_equal 1, kinds_of(opt_function(text), M::NewVariant).length
  end

  def test_unused_payload_binding_keeps_the_variant_field_read
    text = "#{SHAPE}def main: Int\n  case Rect(5, 6)\n  in Rect(w, h)\n    9\n  else\n    0\n  end\nend\n"
    function = opt_function(text)
    assert_equal 2, kinds_of(function, M::VariantField).length, "trapしうる命令は、結果が未使用でも消さない"
  end

  def test_constant_enum_values_are_not_folded
    text = "#{SHAPE}#{M8EnumPrograms::AREA}def main: Int\n  case Circle(3)\n  in Circle(r)\n    r\n  else\n    0\n  " \
           "end\nend\n"
    function = opt_function(text)
    assert_equal 1, kinds_of(function, M::NewVariant).length
    assert_equal 1, kinds_of(function, M::IsVariant).length
  end

  # 未使用の列挙値の payload の副作用(呼出し)とtrap(除算)は、割当てを消しても残る。
  def test_unused_enum_keeps_the_effects_and_traps_of_its_payload
    text = "#{TICK}#{SHAPE}def main: Int\n  log: Array[Int] = []\n  z = 0\n  s = Rect(tick(log, 1), 2 / z)\n  " \
           "log[0]\nend\n"
    result = optimized(text)
    main = result.program.functions.last
    assert_equal 1, kinds_of(main, M::Call).length
    assert_includes terminators(main).map(&:class), M::Trap
    assert_empty kinds_of(main, M::NewVariant)
    assert_equal run_reference(text).trap, run_interp_of(result.program).trap
    assert_equal run_reference(text).trap, run_vm_of(result.program).trap
  end

  def test_unused_division_by_zero_payload_keeps_the_trap
    text = M8EnumPrograms::TRAPS.fetch("unused division by zero payload still traps")
    result = optimized(text)
    assert_equal run_reference(text).trap, run_interp_of(result.program).trap
    assert_equal run_reference(text).trap, run_vm_of(result.program).trap
  end

  # 評価順: payloadの計算(呼出し)の並びは、最適化の前後で同じ相対順序。
  def test_relative_order_of_payload_effects_is_preserved
    text = "#{TICK}#{SHAPE}def main: Int\n  log: Array[Int] = []\n  a = Rect(tick(log, 1), tick(log, 2))\n  " \
           "b = Rect(tick(log, 3), 0)\n  case a\n  in Rect(x, y)\n    log[0] * 100 + log[1] * 10 + log[2] + y * 0\n  " \
           "else\n    0\n  end\nend\n"
    order = ->(program) { kinds_of(program.functions.last, M::Call).map { |call| call.span.start_byte } }
    assert_equal 3, order.call(ssa(text)).length
    assert_equal order.call(ssa(text)), order.call(optimized(text).program)
    assert_equal 123, run_interp_of(optimized(text).program).value
  end

  def test_optimized_enum_programs_keep_value_and_ssa_validity
    M8EnumPrograms::VALUES.each do |name, (text, expected)|
      program = optimized(text).program
      M::Verifier.new.verify(program)
      assert_equal expected, run_interp_of(program).value, name
      assert_equal expected, run_vm_of(program).value, name
    end
  end

  def test_optimized_enum_traps_match_the_reference
    M8EnumPrograms::TRAPS.each do |name, text|
      program = optimized(text).program
      assert_equal run_reference(text).trap, run_interp_of(program).trap, name
      assert_equal run_reference(text).trap, run_vm_of(program).trap, name
    end
  end
end
