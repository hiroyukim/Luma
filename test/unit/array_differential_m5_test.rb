# frozen_string_literal: true

require "minitest/autorun" unless defined?(Minitest::Test)
require "array_helpers"
require "array_programs"

# Issue #14(Array)受け入れ条件: 値・範囲外trap・評価順が、参照評価器・VM・--gc-stress のVMで一致する。
# 根拠: compiler_blueprint 3.4(範囲外はtrap)、3.6、13節(差分検証)、7節(GC)、ADR 0016 第1節、ADR 0017。
class ArrayDifferentialM5Test < Minitest::Test
  include ArrayHelpers

  ArrayPrograms::VALUES.each do |name, (text, expected)|
    define_method("test_value_agrees_#{name.tr(' ', '_')}") do
      all_three(text).each do |result|
        refute result.trapped?, name
        assert_equal expected, result.value, name
      end
    end
  end

  ArrayTrapPrograms::TRAPS.each do |name, text|
    define_method("test_trap_agrees_#{name.tr(' ', '_')}") do
      ref, vm, stress = all_three(text)
      assert ref.trapped?, name
      assert_equal ref.trap, vm.trap
      assert_equal ref.trap, stress.trap
    end
  end

  def test_out_of_range_is_r003_at_the_access_span
    text = "def main: Int\n  xs = [1, 2]\n  xs[2]\nend\n"
    trap = all_three(text).first.trap
    assert_equal "LUMA-R003", trap.code
    assert_equal "xs[2]", text.byteslice(trap.primary_span.start_byte...trap.primary_span.end_byte)
    assert_includes trap.message, "2"
  end

  def test_set_out_of_range_span_is_the_call
    text = "def main: Int\n  xs = [1]\n  xs.set(3, 5)\n  0\nend\n"
    trap = all_three(text).last.trap
    assert_equal "LUMA-R003", trap.code
    assert_equal "xs.set(3, 5)", text.byteslice(trap.primary_span.start_byte...trap.primary_span.end_byte)
  end

  def test_division_in_index_wins_over_range
    assert_equal "LUMA-R001", all_three(ArrayTrapPrograms::TRAPS["index expression traps first"]).first.trap.code
    assert_equal "LUMA-R001", all_three(ArrayTrapPrograms::TRAPS["index checked after value evaluated"]).last.trap.code
  end

  def test_expression_mode_array_value
    ast = parse("[1, 2, 3]")
    ref = Luma::Evaluator.new.evaluate(ast)
    vm = Luma::VM.new.run(Luma::Compiler.new.compile(ast))
    assert_equal [1, 2, 3], ref.value
    assert_equal [1, 2, 3], vm.value
  end

  def test_array_of_strings_materializes_as_strings
    vm = Luma::VM.new.run(Luma::Compiler.new.compile(parse("[\"a\", \"b\"]")))
    assert_equal %w[a b], vm.value
  end

  def test_compiler_emits_array_instructions_and_type_table
    program = compile("def main: Int\n  xs = [1, 2]\n  xs.push(3)\n  xs.set(0, 1)\n  xs[0]\nend\n")
    ops = program.instructions.map(&:opcode)
    assert_includes ops, :NEW_ARRAY
    assert_equal %i[ARRAY_PUSH ARRAY_SET INDEX_GET], ops & %i[ARRAY_PUSH ARRAY_SET INDEX_GET]
    assert_equal [:"Array[Int]"], program.array_types
    new_array = program.instructions.find { |i| i.opcode == :NEW_ARRAY }
    assert_equal [0, 2], new_array.operand
  end

  def test_empty_array_instruction_carries_its_type
    program = compile("def main: Int\n  xs: Array[String] = []\n  0\nend\n")
    assert_equal [:"Array[String]"], program.array_types
    assert_equal [0, 0], program.instructions.find { |i| i.opcode == :NEW_ARRAY }.operand
  end

  def test_vm_trace_shows_array_values
    out = StringIO.new
    Luma::VM.new(trace: out).run(compile("[1, 2][1]"))
    assert_includes out.string, "[[1, 2], 1]"
  end
end
