# frozen_string_literal: true

require "m8_helpers"
require "m4_programs"

# Issue #26 受け入れ条件4: 参照評価器・非最適化VM(AST経路)・MIR経由のVM・MIRインタプリタで、値とtrapが一致する。
# 根拠: compiler_blueprint 7節(参照評価器との比較)・13節、CLAUDE.md 第7節、ADR 0027 第5節。
# trapはcode・メッセージ・Span(バイト範囲)がすべて一致することを確かめる。
class MIRDifferentialM8Test < Minitest::Test
  include M8Helpers

  def results(text)
    {
      "evaluator" => run_reference(text), "ast-vm" => run_ast_vm(text),
      "mir-vm" => run_mir_vm(text), "mir-interp" => run_mir_interp(text)
    }
  end

  def assert_all_agree(text, label = text)
    all = results(text)
    reference = all.fetch("evaluator")
    all.each do |name, result|
      assert_equal reference.trapped?, result.trapped?, "#{label}: #{name}"
      if reference.trapped?
        assert_equal(reference.trap, result.trap,
                     "#{label}: #{name}")
      else
        assert_equal(reference.value, result.value,
                     "#{label}: #{name}")
      end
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

  def test_division_by_zero_trap_has_code_and_division_span
    text = "def main: Int\n  x = 0\n  10 / x\nend\n"
    result = run_mir_vm(text)
    assert_equal "LUMA-R001", result.trap.code
    assert_equal [text.index("10 / x"), text.index("10 / x") + 6], bytes_of(result.trap.primary_span)
    assert_equal "division by zero (/)", result.trap.message
  end

  def test_rem_trap_reports_percent
    assert_equal "division by zero (%)", run_mir_interp("def main: Int\n  7 % (3 - 3)\nend\n").trap.message
  end

  def test_recursion_limit_boundary_agrees
    [998, 999].each { |depth| assert_all_agree(chain(depth), "depth #{depth}") }
    assert_equal "LUMA-R002", run_mir_vm(chain(999)).trap.code
    assert_equal 0, run_mir_interp(chain(998)).value
  end

  def test_r002_span_is_the_call_that_hit_the_limit
    text = chain(999)
    start = text.index("down(n - 1)")
    assert_equal [start, start + 11], bytes_of(run_mir_interp(text).trap.primary_span)
    assert_equal bytes_of(run_mir_interp(text).trap.primary_span), bytes_of(run_mir_vm(text).trap.primary_span)
  end

  # 評価順: 左から右。左でtrapしたら右は評価しない。
  def test_left_operand_trap_wins
    text = "def main: Int\n  (1 / 0) + (2 % 0)\nend\n"
    assert_equal "division by zero (/)", assert_all_agree(text).trap.message
  end

  def test_negative_division_truncates_toward_zero
    assert_equal(-4, assert_all_agree("def main: Int\n  (0 - 7) / 2 + (0 - 7) % 2\nend\n").value)
  end

  def test_unit_and_bool_results
    assert_equal :unit, assert_all_agree("def main: Unit\n  ()\nend\n").value
    assert_equal true, assert_all_agree("1 < 2").value
  end

  def test_random_programs_fixed_seed
    rng = Random.new(20_261_225)
    trapped = Array.new(200) { assert_all_agree(random_program(rng)) }.count(&:trapped?)
    assert_operator trapped, :>, 5, "generator should exercise traps"
    assert_operator trapped, :<, 195, "generator should exercise values"
  end

  def test_random_loop_programs_fixed_seed
    rng = Random.new(11)
    60.times do
      text = "def main: Int\n  i = 0\n  s = 0\n  while i < #{rng.rand(0..6)}\n    " \
             "s = s + 100 / (#{rng.rand(0..3)} - i)\n    i = i + #{rng.rand(1..3)}\n  end\n  s\nend\n"
      assert_all_agree(text)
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
      "(#{gen_bool(rng, depth - 1)}) #{%w[&& ||].sample(random: rng)} (#{gen_bool(rng, depth - 1)})"
    else
      "#{gen_int(rng, depth - 1)} #{%w[< <= > >= == !=].sample(random: rng)} #{gen_int(rng, depth - 1)}"
    end
  end
end
