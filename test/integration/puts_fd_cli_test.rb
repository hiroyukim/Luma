# frozen_string_literal: true

require "minitest/autorun" unless defined?(Minitest::Test)
require "test_helper"
require "tmpdir"
require "rbconfig"

# Issue #61(単位3)。--disable-gems の別プロセスで、puts が fd 1 へ書くこと、stdout と stderr の分離、行数プログラム、
# 閉じた標準出力・壊れたパイプでの挙動(ADR 0071)を確かめる。根拠: self_hosting.md 7節 SH1、ADR 0025 判断8・9、ADR 0071。
class PutsFdCLITest < Minitest::Test
  include LumaTestHelper

  # puts の後に Err を返す。標準出力と標準エラーが混ざらず、終了コードが1。
  FAILING = <<~LUMA
    require "std/io"
    require "std/error"

    def main: Result[Unit, Error]
      puts("日本語 out")
      Err(Error.new(kind: Failed, message: "boom"))
    end
  LUMA

  MANY = <<~'LUMA'
    require "std/io"

    def main: Int
      i = 0
      while i < 200
        puts("line #{i}")
        i = i + 1
      end
      7
    end
  LUMA

  # puts を200回(戻り値は Unit)。出力先が壊れても最後まで実行して終了0になることの検査に使う。
  MANY_UNIT = <<~'LUMA'
    require "std/io"

    def main: Unit
      i = 0
      while i < 200
        puts("line #{i}")
        i = i + 1
      end
    end
  LUMA

  def test_lines_example_runs_without_gems_and_prints_the_count
    out, err, code = run_luma("run", "examples/lines/main.lm")
    assert_equal ["3\n", "", 0], [out, err, code]
  end

  def test_lines_example_with_gc_stress_gives_the_same_result
    out, err, code = run_luma("run", "--gc-stress", "examples/lines/main.lm")
    assert_equal ["3\n", "", 0], [out, err, code]
  end

  def test_lines_example_built_to_lbc_and_exec_gives_the_same_result
    Dir.mktmpdir do |dir|
      lbc = File.join(dir, "lines.lbc")
      _out, _err, code = run_luma("build", "examples/lines/main.lm", "-o", lbc)
      assert_equal 0, code
      out, err, code = run_luma("exec", lbc)
      assert_equal ["3\n", "", 0], [out, err, code]
    end
  end

  def test_stdout_and_stderr_are_separate_and_the_exit_code_is_one
    with_program(FAILING) do |path|
      out, err, code = run_luma("run", path)
      assert_equal ["日本語 out\n", "error: boom\n", 1], [out, err, code]
    end
  end

  def test_exec_of_a_built_lbc_prints_through_the_standard_output
    with_program(FAILING) do |path|
      lbc = "#{path}.lbc"
      _out, _err, code = run_luma("build", path, "-o", lbc)
      assert_equal 0, code
      out, err, code = run_luma("exec", lbc)
      assert_equal ["日本語 out\n", "error: boom\n", 1], [out, err, code]
    end
  end

  def test_many_lines_with_gc_stress
    with_program(MANY) do |path|
      out, err, code = run_luma("run", "--gc-stress", path)
      assert_equal ["#{(0...200).map { |i| "line #{i}\n" }.join}7\n", "", 0], [out, err, code]
    end
  end

  # ADR 0071 暫定判断: 標準出力が閉じていても、puts の失敗は捨てて実行を続ける(従来はRuby例外で異常終了)。
  def test_closed_stdout_does_not_crash_the_program
    with_program(MANY_UNIT) do |path|
      _, err_w = IO.pipe
      pid = Process.spawn(RbConfig.ruby, "--disable-gems", "-I#{File.join(ROOT, 'lib')}", File.join(ROOT, "bin/luma"),
                          "run", path, chdir: ROOT, 1 => :close, 2 => err_w)
      err_w.close
      _, status = Process.wait2(pid)
      assert_equal 0, status.exitstatus
    end
  end

  def test_broken_pipe_does_not_crash_the_program
    with_program(MANY_UNIT) do |path|
      reader, writer = IO.pipe
      reader.close
      err_r, err_w = IO.pipe
      pid = Process.spawn(RbConfig.ruby, "--disable-gems", "-I#{File.join(ROOT, 'lib')}", File.join(ROOT, "bin/luma"),
                          "run", path, chdir: ROOT, 1 => writer, 2 => err_w)
      writer.close
      err_w.close
      _, status = Process.wait2(pid)
      assert_equal ["", 0], [err_r.read, status.exitstatus]
    end
  end

  def with_program(text)
    Dir.mktmpdir do |dir|
      path = File.join(dir, "p.lm")
      File.write(path, text)
      yield path
    end
  end
end
