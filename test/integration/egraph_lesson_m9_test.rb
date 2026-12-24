# frozen_string_literal: true

require "test_helper"
require_relative "../../bench/egraph_compare"

# Issue #30 受け入れ条件4・5(教材・研究記録)。教材に貼った観察出力が、実際のコマンドの出力と一致し続けることを確かめる
# (少数の抜粋の一致だけを見る。表示の些細な変更で全体を壊さない)。根拠: CLAUDE.md 第10節、compiler_blueprint 13節(教材出力)。
class EGraphLessonM9Test < Minitest::Test
  include LumaTestHelper

  LESSON = File.join(ROOT, "docs", "lessons", "m9-egraph.md")
  RESEARCH = File.join(ROOT, "docs", "research", "R002-egraph.md")

  def lesson = File.read(LESSON)

  # CLAUDE.md 第10節 1〜5
  def test_lesson_has_the_required_sections
    text = lesson
    %w[解決する問題 小さい入力例 用語とクラスの対応 実行コマンドと期待出力 意図的な失敗例 制約と次の発展].each do |heading|
      assert_match(/^## .*#{heading}/, text, heading)
    end
  end

  def test_lesson_table_matches_the_tool_output
    report = EGraphCompare.format_report(EGraphCompare.analyze(File.read(File.join(ROOT, "examples/egraph.lm"))))
    table = report.lines.grep(/^(scale|shift|cancel|guard|main)\s/).first(5).map(&:rstrip)
    table.each { |line| assert_includes lesson, line }
  end

  def test_lesson_cutoff_table_matches_the_tool_output
    limits = Luma::MIR::EGraph::Limits.new(max_iterations: 1)
    report = EGraphCompare.format_report(EGraphCompare.analyze(File.read(File.join(ROOT, "examples/egraph.lm")),
                                                               limits: limits))
    report.lines.grep(/iteration_limit/).each { |line| assert_includes lesson, line.rstrip }
  end

  def test_lesson_ir_excerpt_matches_the_cli
    out, = run_luma("ir", "examples/egraph.lm", "--egraph")
    extract = out[/^\[egraph\] shift extract\n.*\n.*\n  reason: .*$/]
    refute_nil extract
    extract.lines.each { |line| assert_includes lesson, line.chomp }
  end

  def test_lesson_states_limits_and_makes_no_speed_or_optimality_claim
    text = lesson
    assert_match(/停止性/, text)
    assert_match(/速度.*(主張しない|優劣は)/, text)
    assert_match(/ADR 0037/, text)
    assert_match(/R002/, text)
  end

  def test_research_record_has_the_adoption_decision_and_the_measurement
    text = File.read(RESEARCH)
    assert_match(/^## .*採否の判定/, text)
    assert_match(/採用|保留|不採用/, text)
    assert_match(/中央値|median/, text)
    assert_match(/Ruby 3\.2\.3/, text)
    assert_match(/抄録のみ/, text)
  end
end
