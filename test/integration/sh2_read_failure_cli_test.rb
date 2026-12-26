# frozen_string_literal: true

require "minitest/autorun" unless defined?(Minitest::Test)
require "test_helper"
require "tmpdir"
require_relative "sh2_main_cli_test"

# Issue #70(SH2): 読込み失敗の文言をC0とC1でそろえる差分テスト。根拠: ADR 0073 決定2、CLAUDE.md 第8節。
class SH2ReadFailureCLITest < Minitest::Test
  include LumaTestHelper

  def c1(*) = run_luma("exec", SH2MainCLITest.c1_lbc, "--", *)

  def c0(*) = run_luma(*)

  # ADR 0073 決定2: 存在しない・権限なし・ディレクトリ・空パスで、C0とC1の1行目が一致し、Ruby内部表現を含まない。
  def test_read_failure_wording_matches_between_c0_and_c1
    Dir.mktmpdir do |dir|
      denied = File.join(dir, "denied.lm")
      File.write(denied, "1\n")
      File.chmod(0o000, denied)
      cases = { "missing" => [File.join(dir, "none.lm"), "No such file or directory"],
                "directory" => [dir, "Is a directory"], "empty path" => ["", "No such file or directory"] }
      cases["permission denied"] = [denied, "Permission denied"] unless Process.uid.zero?
      cases.each do |name, (path, reason)|
        expected = "luma: cannot read #{path}: #{reason}\n"
        assert_equal ["", expected, 2], c0("tokens", path), "C0 #{name}"
        assert_equal ["", expected, 2], c1("tokens", path), "C1 #{name}"
        refute_includes expected, "rb_sysopen"
      end
    end
  end
end
