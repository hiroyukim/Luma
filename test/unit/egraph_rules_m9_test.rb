# frozen_string_literal: true

require "test_helper"
require_relative "egraph_rules_helpers"

# Issue #29 受け入れ条件1(書換規則)・3(抽出のコスト・決定性)・4(上限での打切り)のe-graph単体テスト。
# 根拠: compiler_blueprint 6節(コストは命令数の簡単な重み付き和、上限、速度の最適性を主張しない)、12節 M9、ADR 0031。
class EGraphRulesM9Test < Minitest::Test
  include EGraphRulesHelpers

  A = %i[leaf a].freeze
  B = %i[leaf b].freeze
  C = %i[leaf c].freeze

  # --- 規則の一覧: 名前と前提を持つ固定集合(受け入れ条件1) ---
  def test_rules_are_a_fixed_named_set_with_premises
    names = EG::Rules::ALL.map(&:name)
    assert_equal %w[comm-add comm-mul assoc-add assoc-mul add-zero sub-zero mul-one mul-zero sub-self
                    fold-add fold-sub fold-mul], names
    assert_equal names.uniq, names
    assert(EG::Rules::ALL.all? { |rule| !rule.premise.empty? })
  end

  # --- 規則ごとの変換(各規則が成り立つこと。6節) ---
  def test_commutativity
    assert equivalent_after_rewrite?(add(A, B), add(B, A))
    assert equivalent_after_rewrite?(mul(A, B), mul(B, A))
    refute equivalent_after_rewrite?(sub(A, B), sub(B, A)), "減算は交換できない"
  end

  def test_associativity
    assert equivalent_after_rewrite?(add(add(A, B), C), add(A, add(B, C)))
    assert equivalent_after_rewrite?(mul(mul(A, B), C), mul(A, mul(B, C)))
    refute equivalent_after_rewrite?(sub(sub(A, B), C), sub(A, sub(B, C))), "減算は結合しない"
  end

  def test_identity_elements
    assert equivalent_after_rewrite?(add(A, const(0)), A)
    assert equivalent_after_rewrite?(add(const(0), A), A)
    assert equivalent_after_rewrite?(sub(A, const(0)), A)
    assert equivalent_after_rewrite?(mul(A, const(1)), A)
    assert equivalent_after_rewrite?(mul(const(1), A), A)
    refute equivalent_after_rewrite?(sub(const(0), A), A), "0 - x は x ではない"
  end

  def test_zero_element_and_self_subtraction
    assert equivalent_after_rewrite?(mul(A, const(0)), const(0))
    assert equivalent_after_rewrite?(mul(const(0), A), const(0))
    assert equivalent_after_rewrite?(sub(A, A), const(0))
    assert equivalent_after_rewrite?(sub(add(A, B), add(B, A)), const(0)), "交換則と合わせて同じ式の差が0"
  end

  def test_constant_folding_and_negative_results
    assert_equal const(5), best_of(add(const(2), const(3))).term
    assert_equal const(-1), best_of(sub(const(2), const(3))).term
    assert_equal const(6), best_of(mul(const(2), const(3))).term
  end

  def test_folding_is_exact_for_arbitrary_precision_ints
    big = 10**30
    assert_equal const(big * big), best_of(mul(const(big), const(big))).term
    assert_equal const(-big), best_of(sub(const(0), const(big))).term
  end

  def test_rules_do_not_equate_different_expressions
    refute equivalent_after_rewrite?(add(A, const(1)), A)
    refute equivalent_after_rewrite?(mul(A, const(2)), add(A, B))
    refute equivalent_after_rewrite?(mul(A, B), add(A, B))
  end

  # --- 正しさ: 抽出した項は元の項と、任意精度Intの割当てで同じ値(固定seed) ---
  def test_extracted_term_has_the_same_value_as_the_original_for_random_terms
    rng = Random.new(2029)
    values = [0, 1, -1, 2, 7, -13, 10**25, -(10**21) + 3]
    80.times do
      term = random_term(rng, 3)
      best = best_of(term, limits: EG::Limits.new(max_nodes: 400, max_iterations: 5))
      3.times do
        env = %i[a b c].to_h { |name| [name, values.sample(random: rng)] }
        assert_equal EG::Terms.evaluate(term, env), EG::Terms.evaluate(best.term, env), EG::Terms.render(term)
      end
    end
  end

  def random_term(rng, depth)
    return [[:leaf, %i[a b c].sample(random: rng)], const(rng.rand(-2..3))].sample(random: rng) if depth.zero? ||
                                                                                                   rng.rand < 0.2

    [%i[add sub mul].sample(random: rng), random_term(rng, depth - 1), random_term(rng, depth - 1)]
  end
end
