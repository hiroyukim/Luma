# frozen_string_literal: true

require "minitest/autorun" unless defined?(Minitest::Test)
require "test_helper"

# Issue #86(C1 の Host 組込み host_*・std/io・std/file の require)の文書の検査。根拠: docs/spec/self_hosting.md 4節・7節 SH3、ADR 0065・0104。
class SH3HostDocsTest < Minitest::Test
  ROOT = LumaTestHelper::ROOT

  def read(path) = File.read(File.join(ROOT, path), encoding: Encoding::UTF_8)

  def test_adr_is_provisional_and_records_the_decisions
    text = read("docs/adr/0104-sh3-host-builtins-and-stdlib-require.md")
    status = text.lines.find { |l| l.include?("状態:") }
    assert_match(/暫定/, status)
    ["#86", "host_open", "host_exit", "open_resource", "ADR 0065", "新しい Host 呼出し", "C0 の挙動は変えない", "Verifier",
     "main.lm"].each do |w|
      assert_includes text, w
    end
  end

  def test_status_md_has_the_host_section_and_does_not_claim_full_self_compile
    status = read("docs/selfhost/status.md")
    section = status[/^## SH3 の Host 組込みと stdlib の require.*?(?=^## )/m]
    refute_nil section
    ["未対応", "固定点)はまだできない", "残る差", "全機能の自己コンパイルではない", "open_resource", "std/io", "std/file"].each do |w|
      assert_includes section, w
    end
  end

  def test_lesson_has_the_required_sections
    lesson = read("docs/lessons/sh3-host-builtins.md")
    ["## 解決する問題と理論用語", "## 小さい入力例と変換前後", "## どのクラス・メソッド・データ構造に対応するか",
     "## 実行コマンドと期待結果", "## 意図的な失敗例", "## 実装の制約と、次に発展させる点"].each { |h| assert_includes lesson, h }
  end

  def test_readme_links_the_lesson_and_adr
    readme = read("README.md")
    %w[docs/lessons/sh3-host-builtins.md docs/adr/0104-sh3-host-builtins-and-stdlib-require.md].each do |p|
      assert_includes readme, p
    end
  end
end
