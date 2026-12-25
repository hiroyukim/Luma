# frozen_string_literal: true

require "m8_helpers"
require "m8_generic_programs"

# Issue #41 受け入れ条件4(ジェネリクスの差分テスト)。根拠: compiler_blueprint 6節・13節、CLAUDE.md 第7節(参照評価器との比較)、
# ADR 0022(単相化)、ADR 0044。参照評価器・AST経路VM・MIR VM・MIRインタプリタ・SSA・最適化で、値とtrap(code・メッセージ・Span)が一致する。
# 固定seedの擬似ランダム比較も含む(正しさの証明ではない)。
class MIRGenericDifferentialM8Test < Minitest::Test
  include M8Helpers

  FUEL = 400_000

  def results(text)
    plain = mir(text)
    ssa_program = Luma::MIR::SSABuilder.new.build(plain)
    opt_program = Luma::MIR::Optimizer.new.optimize(ssa_program).program
    {
      "evaluator" => run_reference(text), "ast-vm" => run_ast_vm(text),
      "mir-vm" => run_vm_of(plain), "mir-interp" => run_interp_of(plain, fuel: FUEL),
      "ssa-vm" => run_vm_of(ssa_program), "ssa-interp" => run_interp_of(ssa_program, fuel: FUEL),
      "opt-vm" => run_vm_of(opt_program), "opt-interp" => run_interp_of(opt_program, fuel: FUEL)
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

  M8GenericPrograms::VALUES.each do |name, (text, expected)|
    define_method("test_generic_value_agrees_#{name.tr(' ,', '__')}") do
      assert_equal expected, assert_all_agree(text, name).value
    end
  end

  M8GenericPrograms::TRAPS.each do |name, text|
    define_method("test_generic_trap_agrees_#{name.tr(' ', '_')}") do
      assert assert_all_agree(text, name).trapped?, name
    end
  end

  def test_division_by_zero_inside_a_specialization_is_r001_at_the_division
    text = M8GenericPrograms::TRAPS.fetch("division by zero inside a generic function")
    trap = assert_all_agree(text).trap
    assert_equal "LUMA-R001", trap.code
    assert_equal [text.index("10 / n"), text.index("10 / n") + 6], bytes_of(trap.primary_span)
  end

  def test_recursion_limit_is_r002
    text = M8GenericPrograms::TRAPS.fetch("recursion limit in a generic function")
    assert_equal "LUMA-R002", assert_all_agree(text).trap.code
  end

  # 固定seedで、型引数(Int/String/Bool/Array[Int])と値の組を選んだ呼出しの和を比べる。
  def test_random_instantiations_fixed_seed
    rng = Random.new(41)
    choices = [["Int", "%d"], ["Bool", "true"], ["String", "\"s%d\""], ["Array[Int]", "[%d, 1]"]]
    20.times do
      calls = Array.new(4) do
        type, literal = choices.sample(random: rng)
        "bytesize(\"#{type}\") * 0 + size_of[#{type}](#{format(literal, rng.rand(10))})"
      end
      sizer = "def size_of[T](x: T): Int\n  g = id[T](x)\n  7\nend\n"
      text = "#{sizer}#{M8GenericPrograms::ID}#{main_of(calls.join(' + '))}"
      assert_all_agree(text)
    end
  end

  def main_of(body) = "def main: Int\n  #{body}\nend\n"

  def test_gc_stress_keeps_value_and_trap_on_both_mir_paths
    texts = M8GenericPrograms::VALUES.values.map(&:first) + M8GenericPrograms::TRAPS.values
    texts.each do |text|
      expected = run_reference(text)
      [run_mir_interp_gc(text).first, run_mir_vm_gc(text).first].each do |result|
        assert_equal expected.trapped?, result.trapped?, text
        outcome = ->(r) { r.trapped? ? r.trap : r.value }
        assert_equal outcome.call(expected), outcome.call(result), text
      end
    end
  end
end
