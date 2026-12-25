# frozen_string_literal: true

require "m8_helpers"
require "m8_interface_programs"

# Issue #42 受け入れ条件3(interface/implの差分テスト・gc-stress)。根拠: compiler_blueprint 13節、CLAUDE.md 第7節(参照評価器との比較)、
# ADR 0026(静的解決)、ADR 0050。参照評価器・AST経路VM・MIR VM・MIRインタプリタ・SSA・最適化で、値とtrap(code・メッセージ・Span)が一致する。
# 固定seedの擬似ランダム比較も含む(正しさの証明ではない)。
class MIRInterfaceDifferentialM8Test < Minitest::Test
  include M8Helpers

  M = M8InterfacePrograms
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

  def outcome(result) = result.trapped? ? result.trap : result.value

  def assert_all_agree(text, label = text)
    all = results(text)
    reference = all.fetch("evaluator")
    all.each do |name, result|
      assert_equal reference.trapped?, result.trapped?, "#{label}: #{name}"
      assert_equal outcome(reference), outcome(result), "#{label}: #{name}"
    end
    reference
  end

  M::VALUES.each do |name, (text, expected)|
    define_method("test_interface_value_agrees_#{name.tr(' ,', '__')}") do
      assert_equal expected, assert_all_agree(text, name).value
    end
  end

  M::TRAPS.each do |name, text|
    define_method("test_interface_trap_agrees_#{name.tr(' ', '_')}") do
      assert assert_all_agree(text, name).trapped?, name
    end
  end

  def test_division_by_zero_inside_a_method_is_r001_at_the_division
    text = M::TRAPS.fetch("division by zero inside a method")
    trap = assert_all_agree(text).trap
    assert_equal "LUMA-R001", trap.code
    assert_equal [text.index("self.v / d"), text.index("self.v / d") + 10], bytes_of(trap.primary_span)
  end

  def test_trap_in_an_argument_happens_before_the_method_runs
    text = M::TRAPS.fetch("trap in an argument before the call")
    trap = assert_all_agree(text).trap
    assert_equal [text.index("1 / 0"), text.index("1 / 0") + 5], bytes_of(trap.primary_span)
  end

  def test_recursion_limit_inside_a_method_is_r002
    assert_equal "LUMA-R002", assert_all_agree(M::TRAPS.fetch("recursion limit inside a method")).trap.code
  end

  # 固定seedで、Rect/Circle/Colorのメソッド呼出しの組み合わせの和を比べる。
  def test_random_method_calls_fixed_seed
    rng = Random.new(42)
    20.times do
      calls = Array.new(4) do
        case rng.rand(3)
        when 0 then "Rect.new(w: #{rng.rand(6)}, h: #{rng.rand(6)}).scale(#{rng.rand(5)})"
        when 1 then "Circle.new(r: #{rng.rand(6)}).scale(#{rng.rand(5)})"
        else "Custom(#{rng.rand(9)}).plus(#{rng.rand(9)})"
        end
      end
      text = "#{InterfacePrograms::PROGRAM.split('def main').first}#{M::COLOR}#{M.main("#{calls.join(' + ')}\n")}"
      assert_all_agree(text)
    end
  end

  # gc-stress(毎割当てで回収)でも値とtrapが変わらない。メソッドの引数・self・戻り値の構造体がルートとして生きている。
  def test_gc_stress_keeps_value_and_trap_on_both_mir_paths
    texts = M::VALUES.values.map(&:first) + M::TRAPS.values
    texts.each do |text|
      expected = run_reference(text)
      [run_mir_interp_gc(text).first, run_mir_vm_gc(text).first].each do |result|
        assert_equal expected.trapped?, result.trapped?, text
        assert_equal outcome(expected), outcome(result), text
      end
    end
  end
end
