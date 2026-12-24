# frozen_string_literal: true

require "m8_helpers"
require "m4_programs"
require "ssa_programs"
require "luma/mir/egraph"
require_relative "../../bench/egraph_compare"

# Issue #30 受け入れ条件1(差分テスト)。参照評価器・非最適化VM・基準最適化・基準+e-graphの値とtrap(code・メッセージ・Span)が
# 一致する。上限を絞った設定(探索を打ち切る)でも一致する。固定seed・燃料上限つき。
# 根拠: compiler_blueprint 13節(差分)、12節 M9、CLAUDE.md 第7節、ADR 0037。ランダム比較は正しさの証明ではない。
class EGraphCompareDifferentialM9Test < Minitest::Test
  include M8Helpers

  EG = Luma::MIR::EGraph
  FUEL = 200_000
  # 探索を意図的に打ち切る設定(ノード数・ラウンド数)も、既定と並べて検査する。
  CONFIGS = {
    "egraph(default)" => EG::Pass::DEFAULT_LIMITS,
    "egraph(max_nodes 6)" => EG::Limits.new(max_nodes: 6),
    "egraph(max_iterations 1)" => EG::Limits.new(max_iterations: 1)
  }.freeze

  def observation(result)
    return [:value, result.value] unless result.trapped?

    span = result.trap.primary_span
    [:trap, result.trap.code, result.trap.message, span && [span.start_byte, span.end_byte]]
  end

  def results(text)
    plain = mir(text)
    ssa_program = Luma::MIR::SSABuilder.new.build(plain)
    base = Luma::MIR::Optimizer.new.optimize(ssa_program).program
    all = {
      "evaluator" => run_reference(text), "unoptimized-vm" => run_vm_of(plain),
      "unoptimized-interp" => run_interp_of(plain, fuel: FUEL),
      "baseline-vm" => run_vm_of(base), "baseline-interp" => run_interp_of(base, fuel: FUEL)
    }
    CONFIGS.each do |name, limits|
      program = Luma::MIR::Optimizer.new(egraph: EG::Pass.new(limits: limits)).optimize(ssa_program).program
      all["#{name}-vm"] = run_vm_of(program)
      all["#{name}-interp"] = run_interp_of(program, fuel: FUEL)
    end
    all
  end

  def assert_all_agree(text, label = text)
    all = results(text)
    reference = observation(all.fetch("evaluator"))
    all.each { |name, result| assert_equal reference, observation(result), "#{label}: #{name}" }
    reference
  end

  # 受け入れ条件1: 既存の手書きプログラム(値とtrap)でも、全構成で一致する。
  M4Programs::VALUES.merge(M4ControlPrograms::VALUES).each do |name, (text, expected)|
    define_method("test_value_agrees_in_all_configs_#{name.tr(' ', '_')}") do
      assert_equal [:value, expected], assert_all_agree(text, name)
    end
  end

  M4TrapPrograms::TRAPS.each do |name, text|
    define_method("test_trap_code_message_and_span_agree_#{name.tr(' ', '_')}") do
      assert_equal :trap, assert_all_agree(text, name).first
    end
  end

  # 領域の外の除算がtrapするとき、e-graphが整理した前後の式があっても、code・メッセージ・Span(除算式の位置)が変わらない。
  def test_division_trap_span_is_preserved_next_to_a_rewritten_region
    text = "def f(x: Int, y: Int): Int\n  (x * 1 + 0) / (y - y)\nend\ndef main: Int\n  f(3, 4)\nend\n"
    observed = assert_all_agree(text)
    assert_equal :trap, observed[0]
    assert_equal "LUMA-R001", observed[1]
    assert_equal "division by zero (/)", observed[2]
    assert_equal [text.index("(x * 1"), text.index("\nend\ndef main")], observed[3]
  end

  # --- 固定seedのランダムなInt式(局所変数で共有を作る。除算は少数で、0で割ってtrapすることもある) ---
  def random_expr(rng, vars, depth)
    return [*vars, "0", "1", "2", "7", rng.rand(-2..5).to_s].sample(random: rng) if depth.zero? || rng.rand < 0.15

    op = rng.rand < 0.08 ? "/" : %w[+ - *].sample(random: rng)
    "(#{random_expr(rng, vars, depth - 1)} #{op} #{random_expr(rng, vars, depth - 1)})"
  end

  def random_program(rng)
    vars = %w[a b c]
    lines = Array.new(rng.rand(1..4)) do |i|
      name = "t#{i}"
      line = "  #{name} = #{random_expr(rng, vars, 3)}"
      vars += [name]
      line
    end
    calls = Array.new(3) { "f(#{Array.new(3) { rng.rand(-3..4) }.join(', ')})" }
    "def f(a: Int, b: Int, c: Int): Int\n#{lines.join("\n")}\n  #{random_expr(rng, vars, 3)}\nend\n" \
      "def main: Int\n  #{calls.join(' + ')}\nend\n"
  end

  def test_random_int_programs_agree_in_all_configs
    rng = Random.new(30)
    observed = Array.new(80) { |i| assert_all_agree(random_program(rng), "random ##{i}") }
    traps = observed.count { |o| o.first == :trap }
    assert_operator traps, :>, 0, "0で割るtrapを含むこと(生成器の確認)"
    assert_operator traps, :<, observed.size, "値を返す例も含むこと"
  end

  def test_random_control_programs_agree_in_all_configs
    rng = Random.new(300)
    10.times { assert_all_agree(SSAPrograms::Random.straight_line(rng)) }
    10.times { assert_all_agree(SSAPrograms::Random.loop_program(rng)) }
  end

  # 打切り設定が実際に探索を打ち切っていること(打切り経路が検査されていることの確認)。
  def test_tight_limits_actually_cut_off_the_search_on_the_random_programs
    rng = Random.new(30)
    reasons = Array.new(40) { EGraphCompare.analyze(random_program(rng), limits: CONFIGS.fetch("egraph(max_nodes 6)")) }
                   .flat_map { |report| report.searches.map(&:stop_reason) }
    assert_includes reasons, :node_limit
    assert_includes reasons, :saturated
  end

  # ランダム比較が見るのは値とtrapだけ。命令数がe-graphで増えないことも、同じ入力で観察する(改善の主張ではない)。
  def test_egraph_never_increases_the_weighted_cost_on_the_random_programs
    rng = Random.new(30)
    40.times do
      EGraphCompare.analyze(random_program(rng)).rows.each do |r|
        assert_operator r.egraph_cost, :<=, r.base_cost
      end
    end
  end
end
