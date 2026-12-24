# frozen_string_literal: true

require "minitest/autorun" unless defined?(Minitest::Test)
require "generic_fn_programs"
require "lbc_helpers"

# Issue #21・#16 の受け入れ条件: ジェネリックな関数の参照評価器・非最適化VM(通常・GC stress)の差分、Verifier、.lbc。
# 根拠: compiler_blueprint 6節・13節(差分検証)、ADR 0015・0019・0022。
class GenericFnDifferentialM7Test < Minitest::Test
  include GenericFnPrograms
  include LbcHelpers

  def self.slug(name) = name.tr(" ", "_").tr("-", "_")

  VALUES.each do |name, (text, expected)|
    define_method("test_value_agrees_#{slug(name)}") do
      ref, vm = both(text)
      refute ref.trapped?, name
      refute vm.trapped?, name
      assert_equal expected, ref.value
      assert_equal expected, vm.value
      stressed = Luma::VM.new(heap: Luma::Heap.new(stress: true)).run(compile(text))
      assert_equal expected, stressed.value, "GC stress changed the result"
    end
  end

  # trapは特殊化しても同じcodeと位置(7節: 値とtrapを保存)。
  def test_trap_agrees_through_a_generic_function
    text = "def boom[T](x: T, d: Int): Int\n  10 / d\nend\n#{main_of('boom[Bool](true, 0)')}"
    ref, vm = both(text)
    assert ref.trapped?
    assert vm.trapped?
    assert_equal ref.trap.code, vm.trap.code
    assert_equal ref.trap.primary_span, vm.trap.primary_span
  end

  def test_compiled_program_has_one_function_per_specialization
    program = compile("#{ID}#{main_of('id[Int](1) + bytesize(id[String]("a")) + id[Int](2)')}")
    assert_equal %w[main id[Int] id[String]].sort, program.functions.map(&:name).sort
    id_int = program.functions.find { |f| f.name == "id[Int]" }
    assert_equal [:Int], id_int.params
    assert_equal :Int, id_int.return_type
  end

  def test_specializations_pass_the_verifier_and_round_trip_through_lbc
    program = compile("#{FNS}#{main_of('unwrap_or[Int](wrap[Int](id[Int](5)), 0)')}")
    Luma::Bytecode::Verifier.new.verify(program)
    again, = Luma::Bytecode::Serializer.load(Luma::Bytecode::Serializer.dump(program))
    assert_equal program.functions.map(&:name), again.functions.map(&:name)
    assert_equal 5, Luma::VM.new.run(again).value
  end
end
