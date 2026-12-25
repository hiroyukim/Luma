# frozen_string_literal: true

require "m4_helpers"

# Issue #60(SH0)。固定seedの小さな型付きプログラムで、
# (1) .lbc が決定的(2回の出力が一致、再読込み後の書出しも一致)、
# (2) 参照評価器・VM・.lbc を読み込んだVM・--gc-stress が値とtrapで一致する。
# 根拠: docs/spec/self_hosting.md 3節、8節(差分テスト、固定seed)。
class SH0DeterminismRandomTest < Minitest::Test
  include M4Helpers

  def random_program(rng)
    "def main: Int\n  a = #{rng.rand(0..4)}\n  b = #{rng.rand(0..4)}\n  c = #{gen_int(rng, 3)}\n  " \
      "xs = [a, b, #{gen_int(rng, 2)}]\n  i = 0\n  s = 0\n  while i < xs.len()\n    s = s + xs[i]\n    i = i + 1\n  " \
      "end\n  " \
      "if #{gen_bool(rng, 2)}\n    s + c\n  else\n    #{gen_int(rng, 3)}\n  end\nend\n"
  end

  def gen_int(rng, depth)
    return [rng.rand(0..4).to_s, "a", "b"].sample(random: rng) if depth.zero? || rng.rand < 0.25

    "(#{gen_int(rng, depth - 1)} #{%w[+ - * / %].sample(random: rng)} #{gen_int(rng, depth - 1)})"
  end

  def gen_bool(rng, depth)
    return %w[true false].sample(random: rng) if depth.zero? || rng.rand < 0.2

    "#{gen_int(rng, depth - 1)} #{%w[< <= > >= == !=].sample(random: rng)} #{gen_int(rng, depth - 1)}"
  end

  def compile(text) = Luma::Compiler.new.compile(Luma::TypeChecker.new.check(parse(text)))

  def run_vm(program, stress: false)
    Luma::VM.new(heap: Luma::Heap.new(stress: stress)).run(program)
  end

  def same?(ref, other)
    return false unless ref.trapped? == other.trapped?

    ref.trapped? ? ref.trap == other.trap : ref.value == other.value
  end

  def assert_deterministic(program, text, src)
    json = Luma::Bytecode::Serializer.dump(program, source: src)
    assert_equal json, Luma::Bytecode::Serializer.dump(compile(text), source: src), text
    reloaded, = Luma::Bytecode::Serializer.load(json)
    assert_equal json, Luma::Bytecode::Serializer.dump(reloaded, source: src), text
    reloaded
  end

  def test_random_programs_deterministic_and_all_paths_agree
    rng = Random.new(20_261_225)
    trapped = 0
    80.times do
      text = random_program(rng)
      program = compile(text)
      src = source(text, path: "r.lm")
      reloaded = assert_deterministic(program, text, src)

      ref = Luma::Evaluator.new.evaluate(parse(text))
      trapped += 1 if ref.trapped?
      [run_vm(program), run_vm(reloaded), run_vm(reloaded, stress: true)].each do |vm|
        assert same?(ref, vm), text
      end
    end
    assert_operator trapped, :>, 0
    assert_operator trapped, :<, 80
  end
end
