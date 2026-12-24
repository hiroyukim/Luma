# frozen_string_literal: true

require "m8_helpers"
require "m8_string_programs"

# Issue #31 受け入れ条件3(ヒープ命令の副作用分類と、dead-code・const-foldへの反映)。
# 根拠: compiler_blueprint 6節(may_trap/reads_state/writes_state/io)、CLAUDE.md 第7節(最適化は評価順・副作用・trapを
# 保存する)、ADR 0030 第4節(割当ての削除可否)。
class MIRStringOptimizerM8Test < Minitest::Test
  include M8Helpers

  M = Luma::MIR
  Effects = Luma::MIR::Optimizer::Effects

  # 命令クラス → [may_trap, reads_state, writes_state, io, allocates]。表そのものを検査する。
  EXPECTED = {
    M::Const => [false, false, false, false, false],
    M::Unary => [false, false, false, false, false],
    M::Phi => [false, false, false, false, false],
    M::Param => [false, false, false, false, false],
    M::LoadLocal => [false, true, false, false, false],
    M::StoreLocal => [false, false, true, false, false],
    M::Call => [true, true, true, true, true],
    M::NewString => [false, false, false, false, true],
    M::Concat => [false, false, false, false, true],
    M::ToS => [false, false, false, false, true],
    M::StrMeasure => [false, false, false, false, false]
  }.freeze

  def test_every_instruction_class_is_classified
    EXPECTED.each do |klass, flags|
      assert_equal flags, Effects::TABLE.fetch(klass).to_a, klass.name
    end
    classes = M.constants.map { |name| M.const_get(name) }.grep(Class)
    all = classes.select { |c| c.method_defined?(:used) && c.method_defined?(:dest) }
    all -= [M::Jump, M::Branch, M::Return, M::Trap, M::Binary]
    assert_empty all - Effects::TABLE.keys, "分類表に無い命令がある"
  end

  def test_binary_div_and_rem_may_trap_but_other_ops_do_not
    span = Luma::Span.new(source_id: 0, start_byte: 0, end_byte: 1)
    make = lambda { |op|
      M::Binary.new(dest: Luma::ValueId.new(2), type: Luma::TypeId.new(0), op: op, left: Luma::ValueId.new(0),
                    right: Luma::ValueId.new(1), span: span)
    }
    assert Effects.of(make.call(:div)).may_trap
    assert Effects.of(make.call(:rem)).may_trap
    refute Effects.of(make.call(:add)).may_trap
  end

  # ADR 0030: 割当ては、trapせず・Hostに触れず・言語から同一性を観察できない(Stringの==は無い)ので、結果が未使用なら消せる。
  def test_allocation_is_removable_but_calls_and_div_are_not
    removable = EXPECTED.slice(M::NewString, M::Concat, M::ToS, M::StrMeasure)
    removable.each_key { |klass| assert Effects::TABLE.fetch(klass).removable?, klass.name }
    refute Effects::TABLE.fetch(M::Call).removable?
    refute Effects::TABLE.fetch(M::StoreLocal).removable?
  end

  def test_foldable_is_only_for_pure_immediate_computation
    assert Effects::TABLE.fetch(M::Unary).foldable?
    refute Effects::TABLE.fetch(M::NewString).foldable?
    refute Effects::TABLE.fetch(M::Concat).foldable?
    refute Effects::TABLE.fetch(M::StrMeasure).foldable?
  end

  def test_unused_strings_are_removed_with_a_logged_reason
    text = "def main: Int\n  s = \"abc\"\n  t = \"\#{s}!\"\n  7\nend\n"
    result = optimized(text)
    function = result.program.functions.first
    heap_kinds = [M::NewString, M::Concat, M::ToS]
    assert_empty(all_instructions(function).select { |i| heap_kinds.include?(i.class) })
    assert_equal 7, run_interp_of(result.program).value
    assert(result.log.any? { |e| e.pass == "dead-code" && e.reason.include?("never used") })
  end

  def test_used_strings_are_kept
    function = opt_function("def main: Int\n  bytesize(\"abc\")\nend\n")
    assert_equal 1, all_instructions(function).grep(M::NewString).length
    assert_equal 1, all_instructions(function).grep(M::StrMeasure).length
  end

  # 未使用の文字列の中の除算は、trapを保存する(割当ては消えても、除算とそのtrap終端は残る)。
  def test_unused_string_containing_a_division_keeps_the_division_and_its_trap
    text = "def f(z: Int): Int\n  t = \"a\#{1 / z}\"\n  5\nend\ndef main: Int\n  f(0)\nend\n"
    result = optimized(text)
    function = result.program.functions.first
    assert_equal(1, all_instructions(function).grep(M::Binary).count { |b| b.op == :div })
    assert_empty(all_instructions(function).grep(M::Concat))
    assert_includes terminators(function).map(&:class), M::Trap
    assert_equal run_reference(text).trap, run_interp_of(result.program).trap
  end

  def test_call_returning_a_string_is_not_removed_even_if_unused
    text = "def f: String\n  \"x\#{1 / 0}\"\nend\ndef main: Int\n  t = f()\n  5\nend\n"
    result = optimized(text)
    assert_equal 1, all_instructions(result.program.functions.last).grep(M::Call).length
    assert_equal run_reference(text).trap, run_interp_of(result.program).trap
  end

  def test_str_measure_of_a_literal_is_not_folded_into_a_const
    function = opt_function("def main: Int\n  bytesize(\"abc\")\nend\n")
    assert_empty(all_instructions(function).grep(M::Const).select { |c| c.value == 3 })
  end

  def test_const_fold_does_not_treat_new_string_as_an_int_const
    assert_equal 4, run_interp_of(optimized("def main: Int\n  bytesize(\"abc\") + 1\nend\n").program).value
  end

  def test_optimized_string_programs_keep_value_and_ssa_validity
    M8StringPrograms::VALUES.each do |name, (text, expected)|
      program = optimized(text).program
      M::Verifier.new.verify(program)
      assert_equal expected, run_interp_of(program).value, name
      assert_equal expected, run_vm_of(program).value, name
    end
  end
end
