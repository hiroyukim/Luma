# frozen_string_literal: true

require_relative "egraph_pass_helpers"

# Issue #29 受け入れ条件4(ログ: 規則・前提・before/after・打切り理由、既存 LogEntry と同じ書式)。
# 根拠: compiler_blueprint 6節(最適化ログ)、ADR 0031。打切りでも結果は正しい。
class EGraphLogM9Test < Minitest::Test
  include EGraphPassHelpers

  # --- ログ(受け入れ条件4) ---
  def test_log_records_rule_premise_before_after_and_extraction
    entries = egraphed(program_of("x * 1 + 0")).log.select { |entry| entry.pass == "egraph" }
    rule = entries.find { |entry| entry.rule == "mul-one" }
    assert_equal ["f", true], [rule.function, rule.reason.include?("a * 1 = a")]
    assert_match(/\(v\d+ \* 1\)/, rule.before)
    assert_match(/\Av\d+\z/, rule.after)
    extract = entries.find { |entry| entry.rule == "extract" }
    assert_kind_of M::Optimizer::LogEntry, extract
    assert_match(/cost 5 -> 0.*saturated/, extract.reason)
  end

  def test_log_prints_in_the_existing_format
    text = M::Optimizer::LogPrinter.new.print(egraphed(program_of("x + 0")).log)
    assert_match(/^\[egraph\] f add-zero$/, text)
    assert_match(/^  before: /, text)
    assert_match(/^  after:  /, text)
    assert_match(/^  reason: /, text)
  end

  def test_node_limit_stops_the_search_and_logs_the_reason_but_the_result_is_correct
    text = program_of("((x + y) + (x + 2)) + ((y + 0) + 3)")
    result = egraphed(text, limits: EG::Limits.new(max_nodes: 8))
    stop = result.log.find { |entry| entry.pass == "egraph" }
    assert_match(/ノード数の上限/, stop.reason)
    assert_equal "search-stopped", stop.rule
    M::Verifier.new.verify(result.program)
    assert_equal run_reference(text).value, run_interp_of(result.program).value
  end

  def test_iteration_limit_is_logged
    text = program_of("((x + y) + (x + 2)) + ((y + 0) + 3)")
    log = egraphed(text, limits: EG::Limits.new(max_iterations: 1)).log
    assert(log.any? { |e| e.pass == "egraph" && e.reason.include?("反復数の上限") })
  end

  def test_time_limit_is_logged_and_the_program_is_unchanged_in_meaning
    text = program_of("((x + y) + (x + 2)) + ((y + 0) + 3)")
    result = egraphed(text, limits: EG::Limits.new(max_time_ns: 1), clock: EGraphHelpers::FakeClock.new(1_000_000_000))
    assert(result.log.any? { |e| e.pass == "egraph" && e.reason.include?("時間の上限") })
    assert_equal run_reference(text).value, run_interp_of(result.program).value
  end
end
