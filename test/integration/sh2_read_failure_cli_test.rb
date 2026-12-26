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
        c0_out, c0_err, c0_code = c0("tokens", path)
        c1_out, c1_err, = c1("tokens", path)
        expected = "luma: cannot read #{path}: #{reason}\n"
        assert_equal expected, c0_err, "C0 #{name}"
        assert_equal 2, c0_code, "C0 #{name}"
        assert_equal "", c0_out, "C0 #{name}"
        assert_equal "", c1_out, "C1 #{name}"
        assert c1_err.start_with?(expected), "C1 #{name}: #{c1_err}"
        refute_includes c0_err, "rb_sysopen"
        refute_includes c0_err, "@ "
      end
    end
  end
end
