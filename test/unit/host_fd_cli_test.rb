# frozen_string_literal: true

require "minitest/autorun" unless defined?(Minitest::Test)
require "tmpdir"
require "host_fd_helpers"

# Issue #58 受け入れ条件: 実のHost(Host::FileSystem#open、標準入出力)を別プロセスのCLIで検査する(--disable-gems)。
# 根拠: CLAUDE.md第3節・第4節、ADR 0066。
class HostFdCliTest < Minitest::Test
  include HostFdHelpers

  def program(data_path)
    <<~LUMA
      def main: Int
        fd = host_open("#{data_path}", 0)
        n = host_read(fd, 100)
        data = host_take_bytes()
        host_close(fd)
        host_write(1, data)
        missing = host_open("#{data_path}.none", 0)
        n * 10 + (0 - missing)
      end
    LUMA
  end

  def test_run_exec_and_gc_stress_agree_on_real_files
    Dir.mktmpdir do |dir|
      data = File.join(dir, "data.txt")
      File.write(data, "abc")
      src = File.join(dir, "p.lm")
      lbc = File.join(dir, "p.lbc")
      File.write(src, program(data))
      expected = ["abc31\n", "", 0] # fd 1 へ abc、続けて main の値 3*10+1
      assert_equal expected, run_luma("run", src)
      assert_equal expected, run_luma("run", "--gc-stress", src)
      assert_equal ["", "", 0], run_luma("build", src, "-o", lbc)
      assert_equal expected, run_luma("exec", lbc)
      assert_equal expected, run_luma("exec", "--gc-stress", lbc)
    end
  end

  def write_program(out)
    <<~LUMA
      def main: Int
        a = host_open("#{out}", 1)
        host_write(a, to_bytes("ab"))
        host_close(a)
        b = host_open("#{out}", 2)
        host_write(b, to_bytes("cd"))
        host_close(b)
        0
      end
    LUMA
  end

  def test_write_and_append_modes_on_a_real_file
    Dir.mktmpdir do |dir|
      out = File.join(dir, "out.txt")
      src = File.join(dir, "p.lm")
      File.write(src, write_program(out))
      assert_equal ["0\n", "", 0], run_luma("run", src)
      assert_equal "abcd", File.binread(out)
    end
  end

  def test_fd_0_reads_the_process_standard_input
    Dir.mktmpdir do |dir|
      src = File.join(dir, "p.lm")
      File.write(src, "def main: Int\n  n = host_read(0, 100)\n  host_take_bytes()\n  n\nend\n")
      assert_equal ["5\n", "", 0], run_luma("run", src, stdin_file: "hello")
    end
  end

  def test_a_failed_open_is_a_value_and_the_exit_code_is_zero
    Dir.mktmpdir do |dir|
      src = File.join(dir, "p.lm")
      File.write(src, "def main: Int\n  0 - host_open(\"#{dir}/none\", 0)\nend\n")
      assert_equal ["1\n", "", 0], run_luma("run", src)
    end
  end
end
