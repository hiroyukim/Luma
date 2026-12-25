# frozen_string_literal: true

require "minitest/autorun" unless defined?(Minitest::Test)
require "test_helper"
require "tmpdir"

# Issue #61(SH1の最初の単位)。examples/file/main.lm を別プロセス(--disable-gems)で実行し、実ファイルへ
# 書いて読み戻す(一時ディレクトリ。stdout・stderr・終了コード・ファイルの中身)。根拠: ADR 0069、self_hosting.md 7節 SH1。
class FileTypeCLITest < Minitest::Test
  include LumaTestHelper

  def test_example_writes_through_the_buffer_and_reads_back_without_gems
    Dir.mktmpdir do |dir|
      path = File.join(dir, "demo.txt")
      out, err, code = run_luma("run", "examples/file/main.lm", "--", path)
      assert_equal ["pending before close: 6\nread back 22 bytes\n", "", 0], [out, err, code]
      assert_equal "hello, buffered world\n", File.read(path)
    end
  end

  def test_example_reports_an_open_failure_as_an_error_with_exit_code_one
    Dir.mktmpdir do |dir|
      out, err, code = run_luma("run", "examples/file/main.lm", "--", File.join(dir, "no", "such", "x.txt"))
      assert_equal ["", 1], [out, code]
      assert_match(/\Aerror: cannot open .*x\.txt: /, err)
    end
  end

  def test_example_with_gc_stress_gives_the_same_result
    Dir.mktmpdir do |dir|
      path = File.join(dir, "demo.txt")
      out, err, code = run_luma("run", "--gc-stress", "examples/file/main.lm", "--", path)
      assert_equal ["pending before close: 6\nread back 22 bytes\n", "", 0], [out, err, code]
    end
  end
end
