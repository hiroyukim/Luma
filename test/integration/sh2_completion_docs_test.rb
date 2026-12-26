# frozen_string_literal: true

require "minitest/autorun" unless defined?(Minitest::Test)
require "test_helper"

# Issue #67(SH2 完了判定)の文書の検査: status.md・教材・ADR 0086 が、完了の範囲(サブセットと全機能の区別、残る差)を述べる。
# 根拠: docs/spec/self_hosting.md 4節(status.md)・7節 SH2、Issue #67、ADR 0086。
class SH2CompletionDocsTest < Minitest::Test
  ROOT = LumaTestHelper::ROOT

  def read(path) = File.read(File.join(ROOT, path), encoding: Encoding::UTF_8)

  # 受け入れ条件3: status.md が SH2 完了の範囲(サブセットと全機能の区別・残る差)を述べる。
  def test_status_md_states_the_scope_of_sh2_completion
    text = read("docs/selfhost/status.md")
    assert_match(/SH2 完了/, text)
    ["サブセット", "全機能", "未移植", "LUMA-R002", "[T: Iface]", "SH3"].each { |w| assert_includes text, w }
    parser_row = text.lines.find { |l| l.start_with?("| Parser / AST") }
    assert_includes parser_row, "移植済み"
    diag_row = text.lines.find { |l| l.start_with?("| 診断") }
    assert_includes diag_row, "移植済み"
    span_row = text.lines.find { |l| l.start_with?("| Span") }
    assert span_row, "Span 行が無い"
    assert_includes span_row, "移植済み"
  end

  # 受け入れ条件3: SH2 では C0 の Resolver 以降は未移植のまま(完了を広げて述べない)。
  def test_status_md_keeps_back_end_unported
    text = read("docs/selfhost/status.md")
    %w[Resolver TypeChecker Verifier].each do |m|
      row = text.lines.find { |l| l.start_with?("| #{m}") }
      assert row, m
      assert_includes row, "未移植", m
    end
  end

  # 受け入れ条件5(教材): SH2 完了報告(サブセット/全機能の区別、未移植、計測した実行時間)。
  def test_lesson_reports_sh2_completion
    text = read("docs/lessons/sh2-completion.md")
    ["サブセット", "全機能", "未移植", "実行時間", "変異", "--disable-gems", "[T: Iface]", "解決する問題", "小さい入力例", "実行コマンド",
     "制約"].each do |w|
      assert_includes text, w
    end
    assert_match(/\d+(\.\d+)?\s*秒/, text, "計測した時間(秒)")
  end

  # ADR 0086 が、暫定判断を記録している。
  def test_adr_0086_exists
    text = read("docs/adr/0086-sh2-completion.md")
    assert_includes text, "#67"
    assert_includes text, "暫定"
  end
end
