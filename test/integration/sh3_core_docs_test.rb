# frozen_string_literal: true

require "minitest/autorun" unless defined?(Minitest::Test)
require "test_helper"

# Issue #75(SH3 の最初の縦スライス)の文書の検査。根拠: docs/spec/self_hosting.md 4節(status.md)・7節 SH3、ADR 0088・0091・0092。
class SH3CoreDocsTest < Minitest::Test
  ROOT = LumaTestHelper::ROOT

  def read(path) = File.read(File.join(ROOT, path), encoding: Encoding::UTF_8)

  # 4節: 「移植済み」は全機能の差分一致だけ。この単位は範囲(Int/Bool/Unit)が限られるので、行は「部分的に移植」と制約を持つ。
  def test_status_rows_are_partial_with_scope_and_remaining_unported
    rows = read("docs/selfhost/status.md").lines.grep(/\A\|/)
    %w[Resolver TypeChecker Compiler Serializer].each do |name|
      row = rows.find { |l| l.start_with?("| #{name}") }
      assert row, name
      assert_includes row, "部分的に移植", name
      assert_includes row, "未移植", name
      refute_includes row, "移植済み", name
      assert_includes row, "ADR 0088", name
    end
    # Verifier は Issue #81(ADR 0108)で全部を移したので、移植済み(sh3_verify_docs_test.rb が詳しく検査する)。
    assert_includes rows.find { |l| l.start_with?("| Verifier") }, "移植済み"
  end

  def test_status_md_states_the_scope_and_limits_of_the_slice
    text = read("docs/selfhost/status.md")
    ["SH3 の最初の縦スライス", "Int・Bool・Unit", "未対応", "C0→C1→C2→C3(固定点)はまだできない", "32→128"].each do |word|
      assert_includes text, word
    end
  end

  def test_adrs_have_a_status_line_and_the_lesson_has_the_required_sections
    %w[0088-sh3-core-build-slice 0091-lbc-json-without-gem-version-dependence 0092-c1-build-cli].each do |name|
      status = read("docs/adr/#{name}.md").lines.find { |l| l.include?("状態:") }
      refute_nil status, "#{name}: 状態の行が無い"
      assert(status.include?("暫定(ユーザー承認待ち") || status.include?("承認済み("), "#{name}: 状態が暫定でも承認済みでもない")
    end
    lesson = read("docs/lessons/sh3-core.md")
    ["## 解決する問題と理論用語", "## 小さい入力例と変換前後", "## どのクラス・メソッド・データ構造に対応するか",
     "## 実行コマンドと期待結果", "## 意図的な失敗例", "## 実装の制約と、次に発展させる点"].each do |h|
      assert_includes lesson, h
    end
  end

  def test_readme_links_the_lesson_and_adrs
    readme = read("README.md")
    %w[docs/lessons/sh3-core.md docs/adr/0088-sh3-core-build-slice.md docs/adr/0092-c1-build-cli.md].each do |path|
      assert_includes readme, path
    end
  end
end
