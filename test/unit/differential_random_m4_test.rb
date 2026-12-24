# frozen_string_literal: true

require "m4_helpers"

# Issue #13 受け入れ条件5: 固定seedの小さな型付きプログラムで、評価器とVMの値・trapが一致する(compiler_blueprint 13節)。
class DifferentialRandomM4Test < Minitest::Test
  include M4Helpers

  def assert_agree(text)
    ast = parse(text)
    ref = Luma::Evaluator.new.evaluate(ast)
    vm = Luma::VM.new.run(Luma::Compiler.new.compile(Luma::TypeChecker.new.check(ast)))
    assert_equal ref.trapped?, vm.trapped?, text
    ref.trapped? ? assert_equal(ref.trap, vm.trap, text) : assert_equal(ref.value, vm.value, text)
    ref
  end

  # ゼロ除算を含み得るので、値とtrap位置の両方が比較される。
  def test_random_programs_fixed_seed
    rng = Random.new(20_261_224)
    trapped = Array.new(300) { assert_agree(random_program(rng)) }.count(&:trapped?)
    assert_operator trapped, :>, 10, "generator should exercise traps"
    assert_operator trapped, :<, 290, "generator should exercise values"
  end

  def test_random_loop_programs_fixed_seed
    rng = Random.new(7)
    100.times do
      step = rng.rand(1..3)
      text = "def main: Int\n  i = 0\n  s = 0\n  while i < #{rng.rand(0..6)}\n    " \
             "s = s + 100 / (#{rng.rand(0..3)} - i)\n    i = i + #{step}\n  end\n  s\nend\n"
      assert_agree(text)
    end
  end

  private

  def random_program(rng)
    "def main: Int\n  a = #{rng.rand(0..4)}\n  b = #{rng.rand(0..4)}\n  c = #{gen_int(rng, 3)}\n  " \
      "if #{gen_bool(rng, 3)}\n    #{gen_int(rng, 3)}\n  else\n    #{gen_int(rng, 3)}\n  end\nend\n"
  end

  def gen_int(rng, depth)
    return [rng.rand(0..4).to_s, "a", "b"].sample(random: rng) if depth.zero? || rng.rand < 0.25

    "(#{gen_int(rng, depth - 1)} #{%w[+ - * / %].sample(random: rng)} #{gen_int(rng, depth - 1)})"
  end

  def gen_bool(rng, depth)
    return %w[true false].sample(random: rng) if depth.zero? || rng.rand < 0.15

    if rng.rand < 0.5
      op = %w[&& ||].sample(random: rng)
      "(#{gen_bool(rng, depth - 1)}) #{op} (#{gen_bool(rng, depth - 1)})"
    else
      "#{gen_int(rng, depth - 1)} #{%w[< <= > >= == !=].sample(random: rng)} #{gen_int(rng, depth - 1)}"
    end
  end
end
