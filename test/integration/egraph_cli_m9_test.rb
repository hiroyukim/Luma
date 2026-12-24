# frozen_string_literal: true

require "minitest/autorun" unless defined?(Minitest::Test)
require "test_helper"
require "tmpdir"

# Issue #29 受け入れ条件5(CLI: luma ir --egraph、luma run --via egraph)・6(examples/egraph.lm)。
# 根拠: compiler_blueprint 6節(最適化ログ)、ADR 0031。既定の `luma run` / `luma ir` は変えない。
class EGraphCLIM9Test < Minitest::Test
  include LumaTestHelper

  EXAMPLE = "examples/egraph.lm"

  def test_ir_egraph_prints_the_optimized_mir_and_the_application_log
    out, err, code = run_luma("ir", EXAMPLE, "--egraph")
    assert_equal 0, code
    assert_equal "", err
    assert_match(/^mir program \(main = s\d+\)$/, out)
    assert_match(/^optimization log:$/, out)
    assert_match(/^\[egraph\] scale mul-one$/, out)
    assert_match(/^  reason: 右辺が定数1: a \* 1 = a/, out)
    assert_match(/^\[egraph\] scale extract$/, out)
    assert_match(/^  before: v4 = \(\(v0 \* 1\) \+ 0\)$/, out)
    assert_match(/^  after:  v4 = v0$/, out)
    assert_match(/region cost 5 -> 0 .*saturated/, out)
    assert_match(/^\[egraph\] cancel sub-self$/, out)
  end

  def test_ir_egraph_output_is_smaller_than_the_baseline_for_variable_expressions
    scale = ["function scale#s0\\(x#s\\d+: Int\\) -> Int \\[ssa\\]", "  bb0 \\(entry\\):",
             "    v0 = param x#s\\d+ : Int", "    return v0"].join("\n")
    egraph, = run_luma("ir", EXAMPLE, "--egraph")
    opt, = run_luma("ir", EXAMPLE, "--opt")
    assert_match(Regexp.new(scale), egraph)
    refute_match(Regexp.new(scale), opt)
    assert_match(/= mul v0, v\d+ : Int/, opt, "基本最適化は x * 1 を残す")
  end

  def test_division_stays_in_the_egraph_output
    out, = run_luma("ir", EXAMPLE, "--egraph")
    guard = out[/^function guard.*?(?=^function main)/m]
    assert_match(/= div v0, v1 : Int/, guard)
    assert_match(%r{trap division-by-zero \(/\)}, guard)
  end

  def test_default_ir_and_opt_do_not_mention_the_egraph
    %w[--ssa --opt].push(nil).each do |flag|
      out, err, code = run_luma(*["ir", EXAMPLE, flag].compact)
      assert_equal 0, code
      assert_equal "", err
      refute_includes out, "[egraph]"
    end
  end

  def test_run_via_egraph_prints_the_same_value_on_every_path
    assert_equal ["22\n", "", 0], run_luma("run", EXAMPLE)
    assert_equal ["22\n", "", 0], run_luma("run", EXAMPLE, "--via", "egraph")
    assert_equal ["22\n", "", 0], run_luma("run", EXAMPLE, "--via=egraph-interp")
    assert_equal ["22\n", "", 0], run_luma("run", EXAMPLE, "--via", "opt")
  end

  def test_trap_is_reported_identically_via_egraph
    Dir.mktmpdir do |dir|
      path = File.join(dir, "trap.lm")
      File.write(path, "def f(x: Int, y: Int): Int\n  (x + 0) / (y * 1)\nend\ndef main: Int\n  f(5, 0)\nend\n")
      results = [[], %w[--via egraph], %w[--via egraph-interp]].map { |args| run_luma("run", path, *args) }
      assert_equal [1], results.map(&:last).uniq
      assert_equal 1, results.map { |r| r[1] }.uniq.length, "同じ診断(code・位置・メッセージ)"
      assert_match(%r{error\[LUMA-R001\]: division by zero \(/\)}, results.first[1])
    end
  end

  def test_type_errors_are_still_reported_before_the_egraph
    Dir.mktmpdir do |dir|
      path = File.join(dir, "bad.lm")
      File.write(path, "def main: Int\n  true + 1\nend\n")
      _out, err, code = run_luma("ir", path, "--egraph")
      assert_equal 2, code
      assert_match(/error\[LUMA-T001\]/, err)
    end
  end

  def test_unknown_via_lists_the_egraph_paths
    _out, err, code = run_luma("run", EXAMPLE, "--via", "jit")
    assert_equal 2, code
    assert_includes err, "egraph, egraph-interp"
  end

  def test_programs_without_a_region_still_work
    out, err, code = run_luma("ir", "examples/arithmetic.lm", "--egraph")
    assert_equal 0, code
    assert_equal "", err
    assert_match(/^optimization log:$/, out)
  end
end
