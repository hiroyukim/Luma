# frozen_string_literal: true

require_relative "egraph_pass_helpers"

# Issue #29 受け入れ条件2(純粋Int領域の抽出と境界)・3(書き戻し・検証)・4(ログ)。
# 根拠: compiler_blueprint 6節(評価順・副作用・trapの保存、コスト、最適化ログ)、12節 M9、CLAUDE.md 第7節、ADR 0031・0032。
class EGraphPassM9Test < Minitest::Test
  include EGraphPassHelpers

  # --- 基準最適化が畳めない式を、e-graphが小さくする(受け入れ条件: 例) ---
  def test_identity_elements_are_removed_where_the_baseline_cannot
    text = program_of("x * 1 + 0")
    assert_equal %i[mul add], ops(opt_function(text, "f")), "基準最適化は代数則を使わない"
    assert_empty ops(egraph_function(text))
    assert_same_value(text)
  end

  def test_reassociation_folds_constants_across_a_variable
    text = program_of("(x + 2) + 3")
    assert_equal %i[add add], ops(opt_function(text, "f"))
    function = egraph_function(text)
    assert_equal [:add], ops(function)
    assert_includes all_instructions(function).grep(M::Const).map(&:value), 5
    assert_same_value(text)
  end

  def test_self_subtraction_and_commuted_difference_become_zero
    text = program_of("(x + y) - (y + x)")
    function = egraph_function(text)
    assert_empty ops(function)
    assert_equal [0], all_instructions(function).grep(M::Const).map(&:value)
    assert_same_value(text)
  end

  def test_multiplication_by_zero_drops_the_other_operand
    text = program_of("x * 0 + y")
    assert_empty ops(egraph_function(text))
    assert_same_value(text)
  end

  def test_result_is_never_costlier_and_unchanged_when_nothing_improves
    text = program_of("x + y")
    assert_equal opt_function(text, "f"), egraph_function(text), "改善が無ければ基準最適化の結果と同じ"
    input = ssa(text)
    assert_equal M::Optimizer.new.optimize(input).program, M::Optimizer.new(egraph: EG::Pass.new).optimize(input).program
  end

  def test_weighted_cost_does_not_increase
    texts = [program_of("x * 1 + 0"), program_of("(x + 2) + 3"), program_of("x * y + y * x"),
             program_of("(x * 2) * 3 - x * 6")]
    texts.each do |text|
      before = weighted(opt_function(text, "f"))
      after = weighted(egraph_function(text))
      assert_operator after, :<=, before, text
    end
  end

  def weighted(function)
    weights = { add: 1, sub: 1, mul: 2 }
    all_instructions(function).sum do |i|
      case i
      when M::Const then 1
      when M::Binary then weights.fetch(i.op, 0)
      else 0
      end
    end
  end

  # --- 書き戻し後もSSA検証を通る。入力は変えない(不変MIR) ---
  def test_result_passes_the_ssa_verifier_and_input_is_not_mutated
    text = program_of("(x + 2) + 3")
    input = ssa(text)
    snapshot = input.dup
    result = M::Optimizer.new(egraph: EG::Pass.new).optimize(input)
    assert_equal snapshot, input
    M::Verifier.new.verify(result.program)
    assert(result.program.functions.all? { |fn| fn.form == :ssa })
  end

  def test_shared_values_used_in_other_blocks_and_phis_keep_their_meaning
    text = <<~LUMA
      def f(x: Int, y: Int): Int
        t = (x + 0) * 1
        r = 0
        if x > y
          r = t + y * 1
        else
          r = t - 0
        end
        r + t
      end
      def main: Int
        f(5, 3) * 100 + f(2, 9)
      end
    LUMA
    assert_same_value(text)
    M::Verifier.new.verify(egraphed(text).program)
  end

  def test_without_egraph_the_optimizer_is_unchanged
    result = baseline(program_of("x * 1 + 0"))
    assert(result.log.none? { |entry| entry.pass == "egraph" })
  end

  def test_egraph_runs_only_on_ssa_programs
    assert_raises(ArgumentError) { M::Optimizer.new(egraph: EG::Pass.new).optimize(mir(program_of("x + 0"))) }
  end
end
