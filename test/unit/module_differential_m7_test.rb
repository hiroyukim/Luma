# frozen_string_literal: true

require "minitest/autorun" unless defined?(Minitest::Test)
require "module_programs"
require "lbc_helpers"

# Issue #19 の受け入れ条件「参照評価器とVMで結果一致」。
# 根拠: compiler_blueprint 7節・13節(参照評価器と非最適化VMで値とtrapを比較)、ADR 0023 第4節。
class ModuleDifferentialM7Test < Minitest::Test
  include ModulePrograms
  include LbcHelpers
  extend ModulePrograms # CASES の組み立てで main_of を使う

  CASES = {
    "calls across modules and the top level" => [PROGRAM, PROGRAM_VALUE],
    "module function with a loop and strings" => [
      "module Text\n  def count(s: String): Int\n    i = 0\n    n = 0\n    while i < 3\n      " \
      "n = n + bytesize(s)\n      i = i + 1\n    end\n    n\n  end\nend\n#{main_of('Text::count("héllo")')}", 18
    ],
    "generic function in a module" => [
      "module G\n  def id[T](x: T): T\n    x\n  end\nend\n" \
      "#{main_of('G::id[Int](40) + bytesize(G::id[String]("ab"))')}", 42
    ],
    "do block through a module function" => [
      "module A\n  def map(xs: Array[Int], f: (Int) -> Int): Array[Int]\n    out: Array[Int] = []\n    " \
      "xs.each do |x| out.push(f(x)) end\n    out\n  end\nend\n" \
      "#{main_of("ys = A::map([1, 2, 3]) do |x| x * 10 end\nys[0] + ys[2]")}", 40
    ],
    "enum and Result in a module" => [
      "module R\n  def half(n: Int): Result[Int, String]\n    if n % 2 == 0\n      Ok(n / 2)\n    else\n      " \
      "Err(\"odd\")\n    end\n  end\n  def quarter(n: Int): Result[Int, String]\n    h = try(half(n))\n    " \
      "half(h)\n  end\nend\n" \
      "#{main_of("case R::quarter(8)\nin Ok(v)\n  v\nin Err(_)\n  -1\nend")}", 2
    ]
  }.freeze

  def self.slug(name) = name.tr(" ", "_")

  CASES.each do |name, (text, expected)|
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

  def test_trap_in_a_module_function_agrees_in_code_and_position
    text = "module M\n  def boom(d: Int): Int\n    10 / d\n  end\nend\n#{main_of('M::boom(0)')}"
    ref, vm = both(text)
    assert ref.trapped?
    assert vm.trapped?
    assert_equal "LUMA-R001", ref.trap.code
    assert_equal ref.trap.code, vm.trap.code
    assert_equal ref.trap.primary_span, vm.trap.primary_span
  end

  def test_compiled_functions_carry_the_qualified_names
    names = compile(PROGRAM).functions.map(&:name)
    assert_equal %w[Geometry::hyp2 Geometry::square Util::twice main square], names.sort
  end

  def test_module_program_passes_the_verifier_and_round_trips_through_lbc
    program = compile(PROGRAM)
    Luma::Bytecode::Verifier.new.verify(program)
    again, = Luma::Bytecode::Serializer.load(Luma::Bytecode::Serializer.dump(program))
    assert_equal program.functions.map(&:name), again.functions.map(&:name)
    assert_equal PROGRAM_VALUE, Luma::VM.new.run(again).value
  end

  def test_evaluator_runs_the_unresolved_ast_directly
    assert_equal PROGRAM_VALUE, Luma::Evaluator.new.evaluate(parse(PROGRAM)).value
  end
end
