# frozen_string_literal: true

require "minitest/autorun" unless defined?(Minitest::Test)
require "test_helper"

# Issue #78(SH3: Loader・Resolver)の文書の検査。根拠: docs/spec/self_hosting.md 4節・7節 SH3、ADR 0102。
class SH3LoaderDocsTest < Minitest::Test
  ROOT = LumaTestHelper::ROOT

  def read(path) = File.read(File.join(ROOT, path), encoding: Encoding::UTF_8)

  def test_adr_is_provisional_and_records_the_decisions
    text = read("docs/adr/0102-sh3-loader-resolver.md")
    status = text.lines.find { |l| l.include?("状態:") }
    assert_includes status, "暫定(ユーザー承認待ち"
    ["#78", "標準ライブラリroot は、`stdlib`", "字句だけの正規化", "C0 の挙動変更", "T052", "`source` を埋め込まない"].each do |w|
      assert_includes text, w
    end
  end

  def test_status_md_has_the_loader_section_and_does_not_claim_full_self_compile
    status = read("docs/selfhost/status.md")
    section = status[/^## SH3 の Loader・Resolver.*?(?=^## )/m]
    refute_nil section
    ["未対応", "固定点)はまだできない", "残る差", "全機能の自己コンパイルではない", "`stdlib`"].each { |w| assert_includes section, w }
    loader_row = status.lines.find { |l| l.start_with?("| Loader(`loader`)") }
    assert_includes loader_row, "部分的に移植"
    assert_includes loader_row, "未移植"
    refute_match(/\A移植済み/, loader_row.split("|")[2].strip)
  end

  def test_lesson_has_the_required_sections
    lesson = read("docs/lessons/sh3-loader-resolver.md")
    ["## 解決する問題と理論用語", "## 小さい入力例と変換前後", "## どのクラス・メソッド・データ構造に対応するか",
     "## 実行コマンドと期待結果", "## 意図的な失敗例", "## 実装の制約と、次に発展させる点"].each { |h| assert_includes lesson, h }
  end

  def test_readme_links_the_lesson_and_adr
    readme = read("README.md")
    %w[docs/lessons/sh3-loader-resolver.md docs/adr/0102-sh3-loader-resolver.md].each { |p| assert_includes readme, p }
  end
end
