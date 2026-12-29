# frozen_string_literal: true

require "test_helper"

# Issue #90(Ruby製VMの高速化)の成果物の検査。根拠: Issue #90 の受け入れ条件、CLAUDE.md 2節(仕様・ADR)・10節(教材)。
#  段階1: 測定の条件と前後の値が docs/vm-performance.md に残る。
#  段階2: 効いた案と、効かなかった案(採らなかった理由つき)が記録される。
#  段階3: 形式に触れる案は ADR 0125 の案として書くだけで、実装しない。ユーザー承認待ち・自動承認の対象外と明記する。
# ADR の状態行は、暫定・承認済みのどちらでも通す(luma-cycle が承認すると書き換わるため)。
class AdrVmPerfDocsTest < Minitest::Test
  ADR = File.join(LumaTestHelper::ROOT, "docs/adr/0125-vm-performance.md")
  DOC = File.join(LumaTestHelper::ROOT, "docs/vm-performance.md")
  LESSON = File.join(LumaTestHelper::ROOT, "docs/lessons/vm-performance.md")

  def adr = File.read(ADR)
  def doc = File.read(DOC)

  def test_adr_has_status_line_and_basis
    assert_path_exists ADR
    assert_match(/状態: \*{0,2}(暫定|承認済み)/, adr.lines.first(5).join)
    assert_match(/Issue #90/, adr)
  end

  def test_stage3_is_marked_as_awaiting_user_approval_and_outside_auto_approval
    section = adr[/^## 段階3.*?(?=^## |\z)/m]
    refute_nil section, "段階3の節が無い"
    assert_match(/ユーザー承認待ち/, section)
    assert_match(/自動承認の対象外/, section)
    assert_match(/実装しない/, section)
  end

  def test_adr_records_adopted_and_rejected_changes
    headings = adr.scan(/^## (.+)$/).flatten.join("\n")
    %w[段階2 採らなかった案 段階3 影響].each { |name| assert_includes headings, name }
  end

  def test_measurement_doc_records_conditions_and_before_after
    assert_path_exists DOC
    %w[日付 Ruby 負荷 コミット メモリ 前 後].each { |k| assert_includes doc, k, "測定記録に「#{k}」が無い" }
    %w[fib.lm loop.lm array_struct.lm].each { |w| assert_includes doc, w }
    assert_match(%r{instr/s|命令/秒}, doc)
    assert_match(/YJIT/, doc)
  end

  def test_doc_lists_ineffective_attempts
    assert_match(/効かなかった/, doc)
  end

  def test_lesson_has_required_parts
    assert_path_exists LESSON
    text = File.read(LESSON)
    %w[問題 実行 制約 発展].each { |k| assert_includes text, k }
    assert_includes text, "bench/vm_bench.rb"
  end
end
