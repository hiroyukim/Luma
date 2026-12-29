# frozen_string_literal: true

require "test_helper"

# ADR 0109(N1 ネイティブバックエンドの案、Issue #100 段階1)が、案として必須の節を持つことの検査。
# 根拠: Issue #100 の段階1の受け入れ条件(13項目)、CLAUDE.md 1節・9節。案を承認済みと誤って書かないための検査でもある。
class AdrNativeBackendDraftTest < Minitest::Test
  ROOT = File.expand_path("..", __dir__)
  ADR = File.join(ROOT, "docs/adr/0109-native-backend-proposal.md")
  CARD = File.join(ROOT, "docs/research/N101-native-backend-survey.md")

  REQUIRED = [
    "ルール適合", "対象", "入力 IR", "値の表現", "ヒープと GC", "trap と終了コード", "Host ABI",
    "範囲の段階分け", "検証方法", "観察手段", "範囲外の整理", "セルフホストとの関係", "速度の主張",
    "推奨", "影響", "未決", "この環境の事実"
  ].freeze

  def adr
    File.read(ADR)
  end

  def test_adr_exists_and_is_a_proposal_awaiting_decision
    assert_path_exists ADR
    assert_match(/状態: \*\*案(\(ユーザーの決定待ち\))?/, adr.lines.first(5).join)
    refute_match(/状態: \*\*承認済み/, adr)
  end

  def test_required_sections_are_present
    headings = adr.scan(/^## (.+)$/).flatten.join("\n")
    REQUIRED.each { |name| assert_includes headings, name, "節「#{name}」が無い" }
  end

  def test_rule_conformance_shows_both_readings
    section = adr[/^## ルール適合.*?(?=^## )/m]
    refute_nil section
    assert_match(/反しない解釈/, section)
    assert_match(/反する解釈/, section)
    assert_match(/ユーザー/, section)
  end

  def test_unsupported_input_exits_with_code_2
    assert_match(/未対応.*終了コード2|終了コード2.*未対応/m, adr)
  end

  def test_research_card_records_search_and_reading_scope
    assert_path_exists CARD
    text = File.read(CARD)
    %w[検索日 検索語 読んだ範囲 限界 採否].each { |k| assert_includes text, k }
  end

  def test_spec_is_not_edited_by_this_proposal
    assert_includes adr, "docs/spec/"
    assert_match(/承認(の)?後/, adr)
  end
end
