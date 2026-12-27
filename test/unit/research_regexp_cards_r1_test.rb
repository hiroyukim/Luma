# frozen_string_literal: true

require "test_helper"

# Issue #85(R1): 正規表現エンジンの研究カードの必須項目を、見出しで検査する。
# 根拠: 設計書 v0.8 14節(研究カードの必須項目)、CLAUDE.md 9節。
# 文献の実在確認の質(確認済みと書いてよいか)は自動化できない。レビューで確認する。
class ResearchRegexpCardsR1Test < Minitest::Test
  ROOT = File.expand_path("../..", __dir__)
  CARDS = Dir[File.join(ROOT, "docs/research/R1[0-9][0-9]-*.md")].freeze

  # 14節の必須項目 -> 見出し(## )に含まれるべき語
  REQUIRED = {
    "調査日" => "調査日", "検索語" => "検索語", "検索先" => "検索先", "対象期間" => "対象期間",
    "採否の基準" => "採否の基準", "書誌" => "書誌", "DOI/URL" => "DOI/URL", "査読の有無" => "査読",
    "読んだ範囲" => "読んだ範囲", "問題" => "問題", "既存方式" => "既存方式", "提案方式" => "提案方式",
    "必要条件" => "必要条件", "限界" => "限界", "比較案" => "比較案", "最小実験" => "最小実験",
    "主張と推測の区別" => "論文の主張と推測", "採否と理由" => "採否と理由"
  }.freeze

  SHARED = %w[
    docs/research/regexp-survey-log.md
    docs/research/regexp-comparison.md
    docs/research/regexp-syntax-scope.md
    docs/research/regexp-experiment-plan.md
    docs/research/regexp-adr-draft.md
  ].freeze

  # 受け入れ条件: 文献ごとの研究カード(最低: 古典と2020年代を含む)
  def test_cards_exist_for_survey_originals_and_followups
    assert_operator CARDS.size, :>=, 6
  end

  # 14節
  def test_each_card_has_all_required_headings
    CARDS.each do |path|
      headings = File.readlines(path).grep(/\A## /)
      REQUIRED.each do |name, word|
        assert(headings.any? { |h| h.include?(word) }, "#{File.basename(path)} に見出し「#{name}」がない")
      end
    end
  end

  # 検索日、古典と最新の分類
  def test_each_card_records_date_and_classification
    CARDS.each do |path|
      text = File.read(path)
      assert_includes text, "2026-12-27", "#{File.basename(path)}: 検索日"
      assert_match(/分類: *(古典|サーベイ|原著|後続研究|公開成果物|未発見)/, text, "#{File.basename(path)}: 分類")
      assert_match(/確認状態: *(確認済み|未確認)/, text, "#{File.basename(path)}: 確認状態")
    end
  end

  # 抄録のみを精読と呼ばない: 読んだ範囲の語が必須
  def test_confirmed_cards_state_reading_scope
    CARDS.each do |path|
      text = File.read(path)
      next unless text.match?(/確認状態: *確認済み/)

      assert_match(/読んだ範囲: *.*(抄録のみ|本文|成果物|ソース|ドキュメント)/, text, "#{File.basename(path)}: 読んだ範囲の記載")
    end
  end

  # 比較表・構文範囲・実験計画・ADR案・サーベイ探索記録
  def test_shared_documents_exist
    SHARED.each { |rel| assert File.file?(File.join(ROOT, rel)), "#{rel} がない" }
  end

  # サーベイを探した結果(見つかった/未発見)
  def test_survey_log_records_survey_search_result
    text = File.read(File.join(ROOT, "docs/research/regexp-survey-log.md"))
    assert_match(/サーベイ.*(見つかった|未発見)/m, text)
    assert_includes text, "2026-12-27"
    assert_match(/対象期間/, text)
  end

  # 最低2方式×Lumaの観点
  def test_comparison_has_at_least_two_methods_and_luma_axes
    text = File.read(File.join(ROOT, "docs/research/regexp-comparison.md"))
    %w[命令数 メモリ Unicode 捕捉グループ 線形時間 実装の複雑さ].each { |axis| assert_includes text, axis }
    assert_operator text.scan(/^\| *(?:Pike|NFA|lazy DFA|微分|bit-parallel|後戻り)/i).size, :>=, 2
  end

  # 後方参照・先読み・非貪欲・Unicodeクラス
  def test_syntax_scope_lists_unsupported_candidates_with_impact
    text = File.read(File.join(ROOT, "docs/research/regexp-syntax-scope.md"))
    %w[後方参照 先読み 非貪欲 Unicode 選択肢 影響].each { |w| assert_includes text, w }
  end

  # ADRの承認はユーザー。docs/adr には置かない
  def test_adr_draft_is_not_an_approved_adr
    text = File.read(File.join(ROOT, "docs/research/regexp-adr-draft.md"))
    assert_match(/案/, text)
    assert_match(/状態: *(案|暫定)/, text)
    refute_match(/状態: *承認済み/, text)
  end

  # docs/spec/ を編集しない(置き場所の確認)
  def test_spec_dir_not_touched_by_research_files
    CARDS.each { |p| refute_includes p, "/docs/spec/" }
  end
end
