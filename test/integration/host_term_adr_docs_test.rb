# frozen_string_literal: true

require "minitest/autorun" unless defined?(Minitest::Test)
require "test_helper"

# Issue #102 の記録の検査: 暫定判断・未検証・仕様未反映が ADR・status に残っていること。根拠: Issue #102 受け入れ条件、ADR 0107。
class HostTermAdrDocsTest < Minitest::Test
  ROOT = LumaTestHelper::ROOT

  def read(path) = File.read(File.join(ROOT, path), encoding: Encoding::UTF_8)

  def test_adrs_are_provisional_and_record_the_decisions_and_unverified_items
    adr = read("docs/adr/0113-terminal-host-abi-impl.md")
    assert_match(/暫定\(ユーザー承認待ち|承認済み\(2026-12-29、luma-cycleが自動承認/, adr.lines.find { |l| l.include?("状態:") })
    ["未決1", "未決2", "未決3", "未決4", "未決5", "InvalidInput", "not a terminal", "host_exit", "未検証", "SIGWINCH",
     "SIGTSTP", "SIGHUP", "他の OS", "docs/spec/", "TERM_RAW", "TERM_SIZE", "POLL", "format_version"].each do |word|
      assert_includes adr, word
    end
    c1 = read("docs/adr/0114-term-instructions-in-c1.md")
    assert_match(/暫定\(ユーザー承認待ち|承認済み\(2026-12-29、luma-cycleが自動承認/, c1.lines.find { |l| l.include?("状態:") })
    ["verify_ops.lm", "symbols.lm", "69"].each { |w| assert_includes c1, w }
    io = read("docs/adr/0115-io-console-and-mode-restore.md")
    ["default gem", "standard_library_md.html", "console_mode", "未検証", "未確認"].each { |w| assert_includes io, w }
  end

  def test_status_and_readme_mention_the_spec_is_not_updated_and_unverified_scope
    status = read("docs/selfhost/status.md")
    assert_includes status, "host_term_raw"
    assert_includes status, "self_hosting.md` 6節には未反映"
    assert_includes read("README.md"), "host_term_raw"
  end
end
