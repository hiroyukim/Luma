# frozen_string_literal: true

require "test_helper"
require_relative "egraph_rules_helpers"

# Issue #29 受け入れ条件3(コスト抽出・決定性)・4(上限での打切り)のe-graph単体テスト。
# 根拠: compiler_blueprint 6節(コストは命令数の重み付き和、上限、速度の最適性を主張しない)、ADR 0031。
class EGraphExtractM9Test < Minitest::Test
  include EGraphRulesHelpers

  A = %i[leaf a].freeze
  B = %i[leaf b].freeze
  C = %i[leaf c].freeze

  # --- 抽出: 重み付き和のコスト(6節)。決定的 ---
  def test_cost_is_a_weighted_instruction_count
    assert_equal 1, EG::Extractor::WEIGHTS.fetch(:const)
    assert_equal 0, EG::Extractor::WEIGHTS.fetch(:leaf)
    assert_equal 1, EG::Extractor::WEIGHTS.fetch(:add)
    assert_equal 2, EG::Extractor::WEIGHTS.fetch(:mul)
    g = graph
    id = insert(g, add(mul(A, B), const(4)))
    assert_equal 2 + 1 + 1, EG::Extractor.new(g).best(id).cost
  end

  def test_extraction_picks_the_cheaper_equivalent
    # x * 1 + 0 → x(コスト0)。(x + 2) + 3 → x + 5 (コスト 1 + 1)
    assert_equal([0, A], best_of(add(mul(A, const(1)), const(0))).then { |b| [b.cost, b.term] })
    best = best_of(add(add(A, const(2)), const(3)))
    assert_equal 2, best.cost
    assert_equal 2, EG::Terms.evaluate(best.term, { a: 0 }) - 3, "値は a + 5"
  end

  def test_extraction_is_deterministic_and_ties_are_broken_by_text
    first = best_of(add(A, B))
    second = best_of(add(B, A))
    assert_equal first.term, second.term, "交換した式は同じ項へ抽出される(同点は表示文字列の順)"
    assert_equal "(a + b)", EG::Terms.render(first.term)
    assert_equal first, best_of(add(A, B))
  end

  def test_available_filter_excludes_unavailable_leaves
    g, id, = saturated(add(A, const(0)))
    best = EG::Extractor.new(g, available: ->(name) { name != :a }).best(id)
    assert_nil best, "葉aが使えないなら、aを含む項は抽出できない"
    assert_equal A, EG::Extractor.new(g).best(id).term
  end

  # --- ログ用の適用記録(規則名・前提・前後) ---
  def test_applications_record_rule_premise_before_and_after
    _g, _id, report = saturated(add(A, const(0)))
    entry = report.applications.find { |a| a.rule == "add-zero" }
    refute_nil entry
    assert_equal "(a + 0)", entry.before
    assert_equal "a", entry.after
    assert_match(/0/, entry.premise)
    assert_equal :saturated, report.stop_reason
  end

  def test_saturation_reports_no_application_when_nothing_matches
    _g, _id, report = saturated(A)
    assert_empty report.applications
    assert_equal :saturated, report.stop_reason
  end

  # --- 上限での打切り(受け入れ条件4)。打切りでも結果は正しい ---
  def test_node_limit_stops_with_reason_and_result_is_still_correct
    term = add(add(add(A, B), C), add(A, add(B, C)))
    g, id, report = saturated(term, limits: EG::Limits.new(max_nodes: 12))
    assert_equal :node_limit, report.stop_reason
    best = EG::Extractor.new(g).best(id)
    env = { a: 5, b: -7, c: 10**20 }
    assert_equal EG::Terms.evaluate(term, env), EG::Terms.evaluate(best.term, env)
  end

  def test_iteration_limit_stops_with_reason
    term = add(add(add(A, B), C), const(0))
    _g, _id, report = saturated(term, limits: EG::Limits.new(max_iterations: 1))
    assert_equal :iteration_limit, report.stop_reason
    assert_equal 1, report.rounds
  end

  def test_time_limit_stops_with_reason
    clock = FakeClock.new(10)
    g = graph(EG::Limits.new(max_time_ns: 100), clock)
    insert(g, add(add(A, B), C))
    clock.step = 1000
    report = EG::Rewriter.new(g).saturate
    assert_equal :time_limit, report.stop_reason
  end
end
