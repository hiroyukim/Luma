# frozen_string_literal: true

require "minitest/autorun" unless defined?(Minitest::Test)
require "test_helper"

# Issue #76(SH3: String・Bytes・Array・Map のコンパイル)の文書の検査。根拠: docs/spec/self_hosting.md 4節(status.md)・7節 SH3、
# ADR 0093・0094・0095。「移植済み」は全機能の差分一致だけなので、この単位の行は「部分的に移植」と制約(残る差)を持つ。
class SH3CollectionsDocsTest < Minitest::Test
  ROOT = LumaTestHelper::ROOT

  def read(path) = File.read(File.join(ROOT, path), encoding: Encoding::UTF_8)

  def test_status_rows_are_partial_and_cite_the_adrs
    rows = read("docs/selfhost/status.md").lines.grep(/\A\|/)
    %w[Resolver TypeChecker Compiler Serializer].each do |name|
      row = rows.find { |l| l.start_with?("| #{name}") }
      assert row, name
      assert_includes row, "部分的に移植", name
      assert_includes row, "未移植", name
      refute_includes row, "移植済み", name
      assert_match(/009[34]/, row, name)
      assert_includes row, "#76", name
    end
  end

  def test_status_md_has_the_second_slice_section_with_scope_and_remaining_differences
    text = read("docs/selfhost/status.md")
    section = text[/^## SH3 の第2の縦スライス.*?(?=^## )/m]
    refute_nil section
    ["文字列", "Bytes", "`Array[T]`", "`Map[K, V]`", "Option[T]", "`stdlib/`", "未対応", "固定点)はまだできない", "残る差",
     "全機能の自己コンパイルではない"].each { |word| assert_includes section, word }
  end

  def test_adrs_have_a_status_line_and_state_the_provisional_decisions
    %w[0093-sh3-collections-slice 0094-sh3-collections-bytecode-tables 0095-sh3-collections-verification].each do |name|
      text = read("docs/adr/#{name}.md")
      status = text.lines.find { |l| l.include?("状態:") }
      refute_nil status, "#{name}: 状態の行が無い"
      assert(status.include?("暫定(ユーザー承認待ち") || status.include?("承認済み("), "#{name}: 状態が暫定でも承認済みでもない")
      assert_includes text, "暫定", "#{name}: 本文に暫定判断の記録が無い"
      assert_includes text, "#76", name
    end
    assert_includes read("docs/adr/0093-sh3-collections-slice.md"), "型付きの木を作る"
  end

  def test_lesson_has_the_required_sections
    lesson = read("docs/lessons/sh3-collections.md")
    ["## 解決する問題と理論用語", "## 小さい入力例と変換前後", "## どのクラス・メソッド・データ構造に対応するか",
     "## 実行コマンドと期待結果", "## 意図的な失敗例", "## 実装の制約と、次に発展させる点"].each do |h|
      assert_includes lesson, h
    end
  end

  def test_readme_links_the_lesson_and_adrs
    readme = read("README.md")
    %w[docs/lessons/sh3-collections.md docs/adr/0093-sh3-collections-slice.md
       docs/adr/0094-sh3-collections-bytecode-tables.md docs/adr/0095-sh3-collections-verification.md]
      .each { |path| assert_includes readme, path }
  end
end
