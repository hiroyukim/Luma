# frozen_string_literal: true

require "minitest/autorun" unless defined?(Minitest::Test)
require "test_helper"
require "tmpdir"
require "open3"

# Issue #88: test/diff_main.rb が作る一時ディレクトリ(luma-c1* など)を、終了時(例外の終了でも)に削除する。
# 根拠: Issue #88 の受け入れ条件(実行の前後で luma-c1* が増えない)、CLAUDE.md 4節(一時ディレクトリ)。
# diff_main.rb は `$PROGRAM_NAME == __FILE__` のときだけ main を走らせるので、-e から load して build_c1 だけを動かす。
class DiffMainCleanupTest < Minitest::Test
  include LumaTestHelper

  def run_with_sandbox(tail)
    Dir.mktmpdir("luma-cleanup-test") do |sandbox|
      code = %(load "test/diff_main.rb"; #{tail})
      _o, err, status = Open3.capture3({ "TMPDIR" => sandbox }, RbConfig.ruby, "-Ilib:test", "-e", code, chdir: ROOT)
      yield Dir.children(sandbox).select { |n| n.start_with?("luma-") }, status, err
    end
  end

  # Issue #88 受け入れ条件1・2: 正常終了のあと、luma-c1* が残らない。
  def test_build_c1_leaves_no_temp_dir_on_normal_exit
    run_with_sandbox("raise 'build_c1 failed' unless File.file?(build_c1)") do |left, status, err|
      assert_predicate status, :success?, err
      assert_empty left
    end
  end

  # Issue #88 受け入れ条件2: 例外で終了しても残らない。
  def test_build_c1_leaves_no_temp_dir_on_exception_exit
    run_with_sandbox("build_c1; raise 'boom'") do |left, status, _err|
      refute_predicate status, :success?
      assert_empty left
    end
  end

  # Issue #88 受け入れ条件2: exit(1) で終了しても残らない。
  def test_build_c1_leaves_no_temp_dir_on_exit_one
    run_with_sandbox("build_c1; exit 1") do |left, status, _err|
      assert_equal 1, status.exitstatus
      assert_empty left
    end
  end
end
