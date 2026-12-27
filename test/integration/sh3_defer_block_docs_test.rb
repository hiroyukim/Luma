# frozen_string_literal: true

require "minitest/autorun" unless defined?(Minitest::Test)
require "test_helper"

# Issue #80(SH3: defer と do ブロック(最小閉包)のコンパイル)の文書の検査。根拠: docs/spec/self_hosting.md 4節・7節 SH3、ADR 0101。
class SH3DeferBlockDocsTest < Minitest::Test
  ROOT = LumaTestHelper::ROOT

  def read(path) = File.read(File.join(ROOT, path), encoding: Encoding::UTF_8)

  def test_adr_has_a_provisional_status_line_and_records_the_decisions
    text = read("docs/adr/0101-sh3-defer-block-slice.md")
    status = text.lines.find { |l| l.include?("状態:") }
    assert(status.include?("暫定(ユーザー承認待ち") || status.include?("承認済み("), "状態が暫定でも承認済みでもない")
    ["#80", "TyFn", "NBlockParam", "暫定判断", "検証せずに `.lbc` を書く", "ジェネリック関数"].each { |w| assert_includes text, w }
  end

  def test_status_md_has_the_fourth_slice_section_and_does_not_claim_full_self_compile
    section = read("docs/selfhost/status.md")[/^## SH3 の第4の縦スライス\(Issue #80.*?(?=^## )/m]
    refute_nil section
    ["`defer do ... end`", "`array.each", "未対応", "固定点)はまだできない", "残る差", "全機能の自己コンパイルではない"].each do |w|
      assert_includes section, w
    end
  end

  def test_lesson_has_the_required_sections
    lesson = read("docs/lessons/sh3-defer-block.md")
    ["## 解決する問題と理論用語", "## 小さい入力例と変換前後", "## どのクラス・メソッド・データ構造に対応するか",
     "## 実行コマンドと期待結果", "## 意図的な失敗例", "## 実装の制約と、次に発展させる点"].each { |h| assert_includes lesson, h }
  end

  def test_readme_links_the_lesson_and_adr
    readme = read("README.md")
    %w[docs/lessons/sh3-defer-block.md docs/adr/0101-sh3-defer-block-slice.md].each { |p| assert_includes readme, p }
  end
end
