# frozen_string_literal: true

require "minitest/autorun" unless defined?(Minitest::Test)
require "test_helper"

# Issue #97: ADR 0124 の記録(状態行は暫定・承認済みの両方で通す)。
class TermScreenAdrDocsTest < Minitest::Test
  def test_adr_0124_records_the_decisions
    adr = File.read(File.join(LumaTestHelper::ROOT, "docs/adr/0124-fake-terminal-integration-harness.md"), encoding: Encoding::UTF_8)
    assert_match(/状態: \*\*(暫定|承認済み)/, adr.lines.first(5).join)
    ["test/term_screen_helpers.rb", "自動承認の対象外", "実 PTY は範囲外", "unknown"].each { |w| assert_includes adr, w }
  end
end
