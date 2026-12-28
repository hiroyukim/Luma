# frozen_string_literal: true

require "minitest/autorun" unless defined?(Minitest::Test)
require "test_helper"

# Issue #89 段階1(端末制御の Host ABI の案)の ADR の検査。根拠: Issue #89 の受け入れ条件、ADR 0105。
class TerminalHostAbiAdrDocsTest < Minitest::Test
  ROOT = LumaTestHelper::ROOT
  PATH = "docs/adr/0107-terminal-host-abi-proposal.md"

  def adr = File.read(File.join(ROOT, PATH), encoding: Encoding::UTF_8)

  def test_status_records_the_users_approval_of_candidate_a
    status = adr.lines.find { |l| l.include?("状態:") }
    assert_includes status, "承認済み(2026-12-29"
    assert_includes status, "候補A"
  end

  def test_covers_every_stage1_criterion
    ["raw", "host_term_size", "host_poll", "部分 read", "host_write", "`--disable-gems`", "Ruby 4.1.0", "3.2.3",
     "非 TTY", "InvalidInput", "診断 code", "`defer`", "`host_exit`", "SIGKILL", "`Bytes`", "全角", "M10", "キャンセル",
     "## 推奨", "## 未決", "docs/dependencies.md", "#91", "#96", "#97", "#98", "ADR 0079"].each do |w|
      assert_includes adr, w
    end
  end

  def test_does_not_edit_the_spec_and_marks_unverified_items
    text = adr
    assert_includes text, "未検証"
    assert_includes text, "未確認"
    assert_includes text, "`docs/spec/` は編集しない"
  end
end
