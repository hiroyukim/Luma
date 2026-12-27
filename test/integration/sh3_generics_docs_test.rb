# frozen_string_literal: true

require "minitest/autorun" unless defined?(Minitest::Test)
require "test_helper"

# Issue #79(SH3: ジェネリック関数の単相化と interface/impl のコンパイル。境界は範囲外)の文書の検査。根拠: docs/spec/self_hosting.md 4節・7節 SH3、ADR 0103。
class SH3GenericsDocsTest < Minitest::Test
  ROOT = LumaTestHelper::ROOT

  def read(path) = File.read(File.join(ROOT, path), encoding: Encoding::UTF_8)

  def test_adr_has_a_status_line_and_records_the_provisional_decisions
    text = read("docs/adr/0103-sh3-generics-interface-slice.md")
    status = text.lines.find { |l| l.include?("状態:") }
    assert(status.include?("暫定(ユーザー承認待ち") || status.include?("承認済み("), "状態が暫定でも承認済みでもない")
    ["#79", "暫定判断", "境界", "TyParam", "関数表の順序", "先入れ先出し", "`Type@Iface.method`"].each { |w| assert_includes text, w }
  end

  # 受け入れ条件4・8: 境界つきの入力が C0 と C1 で違うことを、既知の差として status.md に固定している。
  def test_status_md_has_the_fourth_slice_section_and_pins_the_bound_difference
    section = read("docs/selfhost/status.md")[/^## SH3 の第4の縦スライス\(Issue #79.*?(?=^## )/m]
    refute_nil section
    ["ジェネリック関数", "`interface`", "境界", "未対応", "既知の差", "固定点)はまだできない", "全機能の自己コンパイルではない"].each do |w|
      assert_includes section, w
    end
  end

  def test_status_md_table_rows_mention_the_new_range
    text = read("docs/selfhost/status.md")
    assert_match(/TypeChecker\(.*Issue #79/, text)
    assert_match(/Compiler\(.*Issue #79/, text)
  end

  def test_lesson_has_the_required_sections
    lesson = read("docs/lessons/sh3-generics.md")
    ["## 解決する問題と理論用語", "## 小さい入力例と変換前後", "## どのクラス・メソッド・データ構造に対応するか",
     "## 実行コマンドと期待結果", "## 意図的な失敗例", "## 実装の制約と、次に発展させる点"].each { |h| assert_includes lesson, h }
    assert_includes lesson, "境界"
  end

  def test_readme_links_the_lesson_and_adr
    readme = read("README.md")
    %w[docs/lessons/sh3-generics.md docs/adr/0103-sh3-generics-interface-slice.md].each do |p|
      assert_includes readme, p
    end
  end
end
