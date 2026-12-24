# frozen_string_literal: true

require "minitest/autorun" unless defined?(Minitest::Test)
require "tmpdir"
require "fileutils"
require "require_programs"

# Issue #20 のCLI: 別プロセスで run/build/exec/ast し、stdout・stderr・終了コードを確認する。
# 根拠: compiler_blueprint 3.6節・9節・12節、ADR 0024。
class RequireCLITest < Minitest::Test
  include RequirePrograms

  def with_project(files)
    Dir.mktmpdir("luma-require") do |dir|
      files.each do |name, text|
        path = File.join(dir, name)
        FileUtils.mkdir_p(File.dirname(path))
        File.write(path, text)
      end
      yield dir
    end
  end

  def test_example_runs_across_files
    out, err, status = run_luma("run", "examples/requires/main.lm")
    assert_equal 0, status, err
    assert_equal "32\n", out
    assert_equal "", err
  end

  def test_project_root_is_the_entry_directory_not_the_working_directory
    with_project("app/main.lm" => "require \"lib/m\"\n#{main_of('M::one()')}",
                 "app/lib/m.lm" => "module M\n  def one: Int\n    1\n  end\nend\n") do |dir|
      out, err, status = run_luma("run", File.join(dir, "app/main.lm"))
      assert_equal [0, "1\n", ""], [status, out, err]
    end
  end

  def test_std_import_without_a_standard_library_is_reported_not_found
    with_project("main.lm" => "require \"std/nothing\"\n#{main_of('1')}") do |dir|
      out, err, status = run_luma("run", File.join(dir, "main.lm"))
      assert_equal [2, ""], [status, out]
      assert_match(/main\.lm:1:9: error\[LUMA-T049\]/, err)
    end
  end

  def test_cycle_is_reported_with_the_position_in_the_closing_file
    with_project("main.lm" => "require \"a\"\n#{main_of('1')}", "a.lm" => "require \"b\"\n",
                 "b.lm" => "\nrequire \"a\"\n") do |dir|
      out, err, status = run_luma("run", File.join(dir, "main.lm"))
      assert_equal [2, ""], [status, out]
      assert_match(%r{/b\.lm:2:1: error\[LUMA-T050\].*a -> b -> a}, err)
    end
  end

  def test_library_top_level_expression_is_reported_in_the_library
    with_project("main.lm" => "require \"a\"\n#{main_of('1')}", "a.lm" => "1 + 2\n") do |dir|
      _, err, status = run_luma("run", File.join(dir, "main.lm"))
      assert_equal 2, status
      assert_match(%r{/a\.lm:1:1: error\[LUMA-T051\]}, err)
    end
  end

  def test_trap_in_a_library_is_reported_at_that_file
    lib = "module Z\n  def f(x: Int): Int\n    10 / x\n  end\nend\n"
    with_project("main.lm" => "require \"z\"\n#{main_of('Z::f(0)')}", "z.lm" => lib) do |dir|
      _, err, status = run_luma("run", File.join(dir, "main.lm"))
      assert_equal 1, status
      assert_match(%r{/z\.lm:3:5: error\[LUMA-R\d+\]}, err)
    end
  end

  def test_build_and_exec_multi_file_program
    with_project("main.lm" => "require \"z\"\n#{main_of('Z::f(5)')}",
                 "z.lm" => "module Z\n  def f(x: Int): Int\n    x * 2\n  end\nend\n") do |dir|
      lbc = File.join(dir, "out.lbc")
      _, err, status = run_luma("build", File.join(dir, "main.lm"), "-o", lbc)
      assert_equal 0, status, err
      out, err, status = run_luma("exec", lbc)
      assert_equal [0, "10\n", ""], [status, out, err]
      out, err, status = run_luma("disasm", lbc)
      assert_equal 0, status, err
      assert_includes out, "function Z::f(Int): Int"
    end
  end

  def test_tokens_command_reads_only_the_entry_file
    out, err, status = run_luma("tokens", "examples/requires/main.lm")
    assert_equal 0, status, err
    assert_match(/^REQUIRE /, out)
  end
end
