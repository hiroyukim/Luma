# frozen_string_literal: true

require "minitest/autorun" unless defined?(Minitest::Test)
require "test_helper"
require "tmpdir"

# Issue #27: `luma ir --ssa` / `--opt` と、`luma run --via ssa|ssa-interp|opt|opt-interp`。根拠: ADR 0028 第9節。
class SSACLIM8Test < Minitest::Test
  include LumaTestHelper

  EXAMPLE = "examples/mir.lm"
  OPT = "examples/opt.lm"

  def test_ir_ssa_prints_phi_param_and_form
    out, err, code = run_luma("ir", EXAMPLE, "--ssa")
    assert_equal 0, code
    assert_equal "", err
    assert_match(/^function gcd#s0\(.*\) -> Int \[ssa\]$/, out)
    assert_match(/^    v\d+ = param a#s\d+ : Int$/, out)
    assert_match(/^    v\d+ = phi \[bb\d+: v\d+, bb\d+: v\d+\] : Int$/, out)
    refute_match(/\bload\b|\bstore\b/, out)
  end

  def test_plain_ir_is_unchanged_by_the_new_forms
    out, _err, code = run_luma("ir", EXAMPLE)
    assert_equal 0, code
    assert_match(/\bload gcd|\bload a#s\d+|\bstore\b/, out)
    refute_match(/\[ssa\]|phi/, out)
  end

  def test_ir_opt_prints_optimized_program_and_log
    out, err, code = run_luma("ir", OPT, "--opt")
    assert_equal 0, code
    assert_equal "", err
    program, log = out.split(/^optimization log:\n/)
    refute_nil log, "最適化ログの見出しがある"
    assert_match(/\[ssa\]/, program)
    assert_match(/^\[const-fold\] main fold-binary$/, log)
    assert_match(/^\[unreachable-blocks\] main /, log)
    assert_match(/^\[dead-code\] main /, log)
    assert_match(/^  before: .+$/, log)
    assert_match(/^  after: +.+$/, log)
    assert_match(/^  reason: .+$/, log)
    refute_match(/\bdiv\b/, program.split("function main").last.lines.grep(/trap/).join, "")
  end

  def test_ir_opt_is_smaller_than_ir_ssa
    ssa_out, = run_luma("ir", OPT, "--ssa")
    opt_out, = run_luma("ir", OPT, "--opt")
    assert_operator opt_out.split(/^optimization log:/).first.lines.length, :<, ssa_out.lines.length
  end

  def test_ir_ssa_and_opt_together_means_opt
    assert_equal run_luma("ir", OPT, "--opt"), run_luma("ir", OPT, "--ssa", "--opt")
  end

  def test_run_via_every_new_path_prints_the_same_value
    outs = %w[ast mir mir-interp ssa ssa-interp opt opt-interp].map { |via| run_luma("run", OPT, "--via", via) }
    assert_equal [["20\n", "", 0]] * 7, outs
    outs = %w[ssa ssa-interp opt opt-interp].map { |via| run_luma("run", EXAMPLE, "--via", via) }
    assert_equal [["7\n", "", 0]] * 4, outs
  end

  def test_trap_is_reported_identically_on_every_path_including_ssa_and_opt
    Dir.mktmpdir do |dir|
      path = File.join(dir, "trap.lm")
      File.write(path, "def main: Int\n  x = 0\n  10 / x\nend\n")
      results = %w[ast mir ssa ssa-interp opt opt-interp].map { |via| run_luma("run", path, "--via", via) }
      assert_equal [1], results.map(&:last).uniq
      assert_equal 1, results.map { |r| r[1] }.uniq.length
      assert_match(%r{trap\.lm:3:3: error\[LUMA-R001\]: division by zero \(/\)}, results.first[1])
    end
  end

  def test_unsupported_syntax_is_still_h001_for_ssa_and_opt
    Dir.mktmpdir do |dir|
      path = File.join(dir, "str.lm")
      File.write(path, "def main: Int\n  s = to_bytes(\"a\")\n  1\nend\n")
      [["ir", path, "--ssa"], ["ir", path, "--opt"], ["run", path, "--via", "opt"]].each do |args|
        out, err, code = run_luma(*args)
        assert_equal 2, code
        assert_equal "", out
        assert_match(/error\[LUMA-H001\]/, err)
      end
    end
  end

  def test_unknown_via_lists_the_choices
    _out, err, code = run_luma("run", OPT, "--via", "jit")
    assert_equal 2, code
    assert_match(
      /unknown --via value: jit \(ast, mir, mir-interp, ssa, ssa-interp, opt, opt-interp, egraph, egraph-interp\)/, err
    )
  end

  def test_hir_does_not_take_ssa_flag
    _out, err, code = run_luma("hir", EXAMPLE, "--ssa")
    assert_equal 2, code
    assert_match(/expected exactly one source path/, err)
  end
end
