# frozen_string_literal: true

require "m8_helpers"
require "m4_programs"
require "ssa_programs"
require "m8_string_programs"
require "luma/mir/egraph"

# Issue #29 受け入れ条件(参照評価器・非最適化・基準最適化・e-graphで値とtrapが一致する)。
# 根拠: CLAUDE.md 第7節、compiler_blueprint 13節、ADR 0031。固定seedのランダム比較は正しさの証明ではない。
class EGraphDifferentialM9Test < Minitest::Test
  include M8Helpers

  FUEL = 200_000

  def results(text)
    plain = mir(text)
    ssa_program = Luma::MIR::SSABuilder.new.build(plain)
    base = Luma::MIR::Optimizer.new.optimize(ssa_program).program
    egraph = Luma::MIR::Optimizer.new(egraph: Luma::MIR::EGraph::Pass.new).optimize(ssa_program).program
    {
      "evaluator" => run_reference(text), "mir-interp" => run_interp_of(plain, fuel: FUEL),
      "opt-vm" => run_vm_of(base), "opt-interp" => run_interp_of(base, fuel: FUEL),
      "egraph-vm" => run_vm_of(egraph), "egraph-interp" => run_interp_of(egraph, fuel: FUEL)
    }
  end

  def assert_all_agree(text, label = text)
    all = results(text)
    reference = all.fetch("evaluator")
    all.each do |name, result|
      assert_equal reference.trapped?, result.trapped?, "#{label}: #{name}"
      assert_equal(reference.trapped? ? reference.trap : reference.value, result.trapped? ? result.trap : result.value,
                   "#{label}: #{name}")
    end
    reference
  end

  M4Programs::VALUES.merge(M4ControlPrograms::VALUES).each do |name, (text, expected)|
    define_method("test_value_agrees_#{name.tr(' ', '_')}") do
      assert_equal expected, assert_all_agree(text, name).value
    end
  end

  M4TrapPrograms::TRAPS.each do |name, text|
    define_method("test_trap_agrees_#{name.tr(' ', '_')}") do
      assert assert_all_agree(text, name).trapped?, name
    end
  end

  SSAPrograms::VALUES.each do |name, (expected, text)|
    define_method("test_ssa_value_agrees_#{name.tr(' ()', '_')}") do
      result = assert_all_agree(text, name)
      assert_equal expected, result.value if expected
    end
  end

  SSAPrograms::TRAPS.each do |name, text|
    define_method("test_ssa_trap_agrees_#{name.tr(' ', '_')}") do
      assert assert_all_agree(text, name).trapped?
    end
  end

  # 文字列(Ref型の値)は領域の外。補間に領域の式を含めても、値は変わらない。
  M8StringPrograms::VALUES.each do |name, (text, expected)|
    define_method("test_string_value_agrees_#{name.tr(' ()', '_')}") do
      assert_equal expected, assert_all_agree(text, name).value
    end
  end

  def test_interpolated_arithmetic_is_simplified_and_agrees
    text = "def f(x: Int): String\n  \"v=\#{x * 1 + 0}\"\nend\ndef main: Int\n  bytesize(f(12 + 0))\nend\n"
    assert_equal 4, assert_all_agree(text).value
  end

  # 引数・加減乗・0と1の定数・まれな除算を含む関数を、0を含む引数で呼ぶ。除算が0で割るとtrapも一致する。
  def arithmetic_program(rng)
    body = random_expr(rng, 4)
    calls = Array.new(3) { "f(#{Array.new(3) { rng.rand(-3..4) }.join(', ')})" }
    "def f(a: Int, b: Int, c: Int): Int\n  #{body}\nend\ndef main: Int\n  #{calls.join(' + ')}\nend\n"
  end

  def random_expr(rng, depth)
    return [%w[a b c 0 1 2 7].sample(random: rng), rng.rand(-2..5).to_s].sample(random: rng) if depth.zero? ||
                                                                                                rng.rand < 0.15

    op = rng.rand < 0.1 ? "/" : %w[+ - *].sample(random: rng)
    "(#{random_expr(rng, depth - 1)} #{op} #{random_expr(rng, depth - 1)})"
  end

  def test_random_arithmetic_programs_agree_with_the_reference
    rng = Random.new(29)
    traps = 0
    60.times do |i|
      traps += 1 if assert_all_agree(arithmetic_program(rng), "arithmetic ##{i}").trapped?
    end
    assert_operator traps, :<, 60
  end

  def test_random_control_programs_agree_with_the_reference
    rng = Random.new(290)
    20.times { assert_all_agree(SSAPrograms::Random.straight_line(rng)) }
    20.times { assert_all_agree(SSAPrograms::Random.loop_program(rng)) }
  end
end
