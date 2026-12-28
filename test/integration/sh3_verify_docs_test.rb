# frozen_string_literal: true

require "minitest/autorun" unless defined?(Minitest::Test)
require "test_helper"

# Issue #81(SH3: Verifier の Luma 移植)の文書の検査。根拠: docs/spec/self_hosting.md 4節(status.md)・7節 SH3、ADR 0096・0097・0098。
class SH3VerifyDocsTest < Minitest::Test
  ROOT = LumaTestHelper::ROOT

  def read(path) = File.read(File.join(ROOT, path), encoding: Encoding::UTF_8)

  # 4節: 「移植済み」は全機能の差分一致だけ。完全な検証(ADR 0108)で、C0 の Verifier の命令66個・全部の表・型を覆ったので、Verifier の行は「移植済み」。
  # 残る差(B001 の文言・JSON のコメント・関数署名の型の分類)と、Issue #81 が残す未達(C1 自身の .lbc を exec が読むときの Ruby 製 Verifier)は、行に書く。
  def test_status_row_for_the_verifier_is_ported_with_the_remaining_differences
    row = read("docs/selfhost/status.md").lines.grep(/\A\|/).find { |l| l.start_with?("| Verifier") }
    refute_nil row
    assert_includes row, "移植済み"
    assert_includes row, "ADR 0108"
    assert_includes row, "命令66個"
    assert_includes row, "B001"
    refute_includes row, "部分的に移植"
    refute_includes row, "未移植"
  end

  def test_status_md_states_the_scope_and_limits_of_the_verifier
    text = read("docs/selfhost/status.md")
    ["SH3 の Verifier", "完全な検証", "命令66個", "B001 の後ろの文言", "コメント", "ADR 0108"].each do |word|
      assert_includes text, word
    end
    section = text[/## SH3 の Verifier.*?(?=\n## )/m]
    refute_nil section
    refute_includes section, "Int・Bool・Unit の命令だけ"
    refute_includes section, "全機能の Verifier ではない"
    assert_includes section, "build"
  end

  def test_adrs_have_a_status_line_and_the_lesson_has_the_required_sections
    %w[0096-sh3-verifier-entry-and-scope 0097-c1-lbc-reader-and-json 0098-sh3-verifier-tests-and-time
       0108-sh3-verifier-full].each do |name|
      status = read("docs/adr/#{name}.md").lines.find { |l| l.include?("状態:") }
      refute_nil status, "#{name}: 状態の行が無い"
      assert(status.include?("暫定(ユーザー承認待ち") || status.include?("承認済み("), "#{name}: 状態が暫定でも承認済みでもない")
    end
    lesson = read("docs/lessons/sh3-verifier.md")
    ["## 解決する問題と理論用語", "## 小さい入力例と変換前後", "## どのクラス・メソッド・データ構造に対応するか",
     "## 実行コマンドと期待結果", "## 意図的な失敗例", "## 実装の制約と、次に発展させる点"].each do |h|
      assert_includes lesson, h
    end
    # 完全な検証(ADR 0108): 型の表現(名前の文字列)、表の検査、defer・ブロックの領域、build が全命令で検証すること。
    ["ADR 0108", "命令66個", "構造体表", "ブロック型表", "LUMA-V016", "LUMA-V017", "LUMA-V018", "未対応は無い"].each do |word|
      assert_includes lesson, word
    end
  end

  # ADR 0108 は暫定(ユーザー承認待ち)で、C0 の公開挙動を変えない(luma-cycle の自動承認の対象にしてよい)。ADR 0096 の決定2と ADR 0100 の決定5は、置き換えたと書く。
  def test_adr_0108_is_provisional_does_not_change_c0_and_supersedes_the_unsupported_path
    adr = read("docs/adr/0108-sh3-verifier-full.md")
    status = adr.lines.find { |l| l.include?("状態:") }
    assert_match(/暫定\(ユーザー承認待ち|承認済み\(2026-12-29、luma-cycleが自動承認/, status)
    assert_includes adr, "C0 の公開挙動は変えない"
    assert_includes adr, "決定5"
    assert_includes adr, "暫定判断"
    refute_includes adr, "自動承認の対象外"
    assert_includes read("docs/adr/0096-sh3-verifier-entry-and-scope.md"), "ADR 0108"
    assert_includes read("docs/adr/0100-sh3-struct-enum-slice.md"), "ADR 0108"
  end

  def test_readme_links_the_lesson_and_adrs_and_compiler_readme_lists_the_files
    readme = read("README.md")
    %w[docs/lessons/sh3-verifier.md docs/adr/0096-sh3-verifier-entry-and-scope.md
       docs/adr/0097-c1-lbc-reader-and-json.md docs/adr/0098-sh3-verifier-tests-and-time.md
       docs/adr/0108-sh3-verifier-full.md].each do |path|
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
