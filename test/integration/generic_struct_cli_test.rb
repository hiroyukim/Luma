# frozen_string_literal: true

require "minitest/autorun" unless defined?(Minitest::Test)
require "test_helper"
require "tmpdir"
require "open3"
require "generic_struct_helpers"

# Issue #92 受け入れ条件: CLI(別プロセス)で `--via mir|ssa|opt`・`--gc-stress` が通常実行と一致し、診断はstderrと終了コード2。
# 根拠: ADR 0130、ADR 0027(--via)、CLAUDE.md 第4節(CLIは別プロセスで検査)。
class GenericStructCliTest < Minitest::Test
  include GenericStructHelpers

  ROOT = File.expand_path("../..", __dir__)

  def luma(*)
    out, err, status = Open3.capture3(RbConfig.ruby, "--disable-gems", "-I#{File.join(ROOT, 'lib')}",
                                      File.join(ROOT, "bin/luma"), *, chdir: ROOT)
    [out, err, status.exitstatus]
  end

  def with_file(text)
    Dir.mktmpdir do |dir|
      path = File.join(dir, "g.lm")
      File.write(path, text)
      yield path
    end
  end

  TEXT, EXPECTED = VALUE_PROGRAMS.fetch("swap through a generic function")

  def test_run_via_every_path_and_gc_stress_agree
    with_file(TEXT) do |path|
      [[], %w[--gc-stress], %w[--via mir], %w[--via ssa], %w[--via opt], %w[--via opt --gc-stress]].each do |flags|
        out, err, code = luma("run", path, *flags)
        assert_equal [EXPECTED.to_s, "", 0], [out.strip, err, code], flags.join(" ")
      end
    end
  end

  def test_diagnostic_goes_to_stderr_with_exit_code_two
    with_file(with_pair("Pair[Int].new(first: 1, second: 2)\n0")) do |path|
      out, err, code = luma("run", path)
      assert_equal ["", 2], [out, code]
      assert_includes err, "LUMA-T024"
    end
  end

  def test_build_and_exec_round_trip
    with_file(TEXT) do |path|
      lbc = "#{path}.lbc"
      assert_equal ["", "", 0], luma("build", path, "-o", lbc)
      out, err, code = luma("exec", lbc)
      assert_equal [EXPECTED.to_s, "", 0], [out.strip, err, code]
    end
  end

  def test_ast_shows_the_generic_declaration
    with_file(PAIR + main_of("0")) do |path|
      out, _err, code = luma("ast", path)
      assert_equal 0, code
      assert_includes out, "StructDef"
    end
  end
end
