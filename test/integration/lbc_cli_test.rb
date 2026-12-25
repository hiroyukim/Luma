# frozen_string_literal: true

require "minitest/autorun" unless defined?(Minitest::Test)
require "lbc_helpers"
require "tmpdir"

# 仕様: docs/spec/compiler_blueprint.md 10節(build/exec/disasm、終了コード0/1/2、stdout/stderrの分離)。
class LbcCLITest < Minitest::Test
  include LbcHelpers

  # 10節: build → exec は run と同じstdout・stderr・終了コード(全例、値とtrap)。
  PROGRAMS.each do |name, text|
    define_method("test_build_exec_matches_run_#{name}") do
      with_files do |dir|
        src = File.join(dir, "p.lm")
        lbc = File.join(dir, "p.lbc")
        File.write(src, text)
        build = run_luma("build", src, "-o", lbc)
        assert_equal ["", "", 0], build
        # exec の診断が指すソースは、.lbc に埋め込んだプロジェクトroot相対パス(self_hosting.md 3節、ADR 0068)。
        # run は指定したパスをそのまま表示するので、ディレクトリ部分だけを除いて比べる。
        out, err, code = run_luma("run", src)
        assert_equal [out, err.gsub("#{dir}/", ""), code], run_luma("exec", lbc)
      end
    end
  end

  def test_trap_exit_code_is_one_with_location
    with_files do |dir|
      src = File.join(dir, "z.lm")
      lbc = File.join(dir, "z.lbc")
      File.write(src, PROGRAMS[:trap])
      run_luma("build", src, "-o", lbc)
      out, err, code = run_luma("exec", lbc)
      assert_equal 1, code
      assert_equal "", out
      assert_match(/z\.lm:2:3: error\[LUMA-R001\]/, err)
    end
  end

  def test_exec_example_files
    Dir[File.join(LumaTestHelper::ROOT, "examples/*.lm")].each do |example|
      with_files do |dir|
        lbc = File.join(dir, "e.lbc")
        direct = run_luma("run", example)
        next unless direct[2].zero?

        assert_equal 0, run_luma("build", example, "-o", lbc)[2]
        assert_equal direct, run_luma("exec", lbc)
      end
    end
  end

  # build: コンパイルエラーは終了コード2でstderr、ファイルは作らない。
  def test_build_compile_error_exits_two_and_writes_nothing
    with_files do |dir|
      src = File.join(dir, "bad.lm")
      lbc = File.join(dir, "bad.lbc")
      File.write(src, "def main: Int\n  true\nend\n")
      out, err, code = run_luma("build", src, "-o", lbc)
      assert_equal 2, code
      assert_equal "", out
      assert_match(/error\[LUMA-/, err)
      refute File.exist?(lbc)
    end
  end

  def test_build_usage_errors
    assert_equal 2, run_luma("build", "examples/arithmetic.lm")[2]
    assert_equal 2, run_luma("build", "-o", "x.lbc")[2]
    assert_equal 2, run_luma("build", "no/such.lm", "-o", "x.lbc")[2]
    assert_equal 2, run_luma("build", "examples/arithmetic.lm", "-o")[2]
  end

  def test_exec_missing_file_and_usage
    assert_equal 2, run_luma("exec")[2]
    assert_equal 2, run_luma("exec", "no/such.lbc")[2]
    assert_equal 2, run_luma("disasm")[2]
    assert_equal 2, run_luma("disasm", "no/such.lbc")[2]
  end

  def test_disasm_prints_listing_to_stdout
    with_files do |dir|
      src = File.join(dir, "f.lm")
      lbc = File.join(dir, "f.lbc")
      File.write(src, PROGRAMS[:functions])
      run_luma("build", src, "-o", lbc)
      out, err, code = run_luma("disasm", lbc)
      assert_equal [0, ""], [code, err]
      assert_includes out, "function square(Int): Int"
      assert_includes out, "CALL"
      assert_includes out, "RETURN"
    end
  end

  def test_exec_supports_run_flags
    with_files do |dir|
      lbc = File.join(dir, "s.lbc")
      run_luma("build", File.join(LumaTestHelper::ROOT, "examples/strings.lm"), "-o", lbc)
      out, err, code = run_luma("exec", lbc, "--gc-stress", "--gc-stats")
      assert_equal 0, code
      assert_equal run_luma("run", "examples/strings.lm")[0], out
      assert_includes err, "gc:"
    end
  end
end
