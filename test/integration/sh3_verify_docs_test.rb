# frozen_string_literal: true

require "minitest/autorun" unless defined?(Minitest::Test)
require "test_helper"

# Issue #81(SH3: Verifier の Luma 移植)の文書の検査。根拠: docs/spec/self_hosting.md 4節(status.md)・7節 SH3、ADR 0096・0097・0098。
class SH3VerifyDocsTest < Minitest::Test
  ROOT = LumaTestHelper::ROOT

  def read(path) = File.read(File.join(ROOT, path), encoding: Encoding::UTF_8)

  # 4節: 「移植済み」は全機能の差分一致だけ。範囲(Int/Bool/Unit の命令)が限られるので、Verifier の行は「部分的に移植」と制約を持つ。
  def test_status_row_for_the_verifier_is_partial_with_scope_and_remaining_unported
    row = read("docs/selfhost/status.md").lines.grep(/\A\|/).find { |l| l.start_with?("| Verifier") }
    refute_nil row
    assert_includes row, "部分的に移植"
    assert_includes row, "未移植"
    assert_includes row, "未対応"
    assert_includes row, "ADR 0096"
    refute_includes row, "| 移植済み"
  end

  def test_status_md_states_the_scope_and_limits_of_the_verifier
    text = read("docs/selfhost/status.md")
    ["SH3 の Verifier", "Int・Bool・Unit", "未対応", "全機能の Verifier ではない", "B001 の後ろの文言", "コメント"].each do |word|
      assert_includes text, word
    end
  end

  def test_adrs_have_a_status_line_and_the_lesson_has_the_required_sections
    %w[0096-sh3-verifier-entry-and-scope 0097-c1-lbc-reader-and-json 0098-sh3-verifier-tests-and-time].each do |name|
      status = read("docs/adr/#{name}.md").lines.find { |l| l.include?("状態:") }
      refute_nil status, "#{name}: 状態の行が無い"
      assert(status.include?("暫定(ユーザー承認待ち") || status.include?("承認済み("), "#{name}: 状態が暫定でも承認済みでもない")
    end
    lesson = read("docs/lessons/sh3-verifier.md")
    ["## 解決する問題と理論用語", "## 小さい入力例と変換前後", "## どのクラス・メソッド・データ構造に対応するか",
     "## 実行コマンドと期待結果", "## 意図的な失敗例", "## 実装の制約と、次に発展させる点"].each do |h|
      assert_includes lesson, h
    end
  end

  def test_readme_links_the_lesson_and_adrs_and_compiler_readme_lists_the_files
    readme = read("README.md")
    %w[docs/lessons/sh3-verifier.md docs/adr/0096-sh3-verifier-entry-and-scope.md
       docs/adr/0097-c1-lbc-reader-and-json.md docs/adr/0098-sh3-verifier-tests-and-time.md].each do |path|
      assert_includes readme, path
    end
    compiler_readme = read("compiler/README.md")
    %w[vprog.lm verify_ops.lm verify.lm lbc_read.lm jread.lm rbinspect.lm].each do |f|
      assert_includes compiler_readme, f
    end
  end

  # CLI の使い方(USAGE)に verify がある。C0 と C1 で同じ文面(差分テストが usage の文面を比べる)。
  def test_usage_lists_verify_in_c0_and_c1
    assert_includes Luma::CLI::USAGE, "luma verify <program.lbc>"
    assert_includes read("compiler/cli.lm"), "luma verify <program.lbc>"
  end
end
