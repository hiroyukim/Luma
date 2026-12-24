# frozen_string_literal: true

require "minitest/autorun" unless defined?(Minitest::Test)
require "test_helper"
require "tmpdir"

# Issue #26 受け入れ条件3(luma hir / luma ir 出力)と、経路の明示(--via)。根拠: compiler_blueprint 4節・10節、ADR 0027。
class IRCLIM8Test < Minitest::Test
  include LumaTestHelper

  EXAMPLE = "examples/mir.lm"

  def test_hir_prints_typed_tree_with_ids
    out, err, code = run_luma("hir", EXAMPLE)
    assert_equal 0, code
    assert_equal "", err
    assert_match(/^hir program \(main = s\d+\)$/, out)
    assert_match(/^types: t0=Int, t1=Bool, t2=Unit, t3=Never, t4=Ref\[String\]$/, out)
    assert_match(/^function gcd#s0\(a#s\d+: Int, b#s\d+: Int\) -> Int\(t0\)$/, out)
    assert_match(/call gcd#s0 : Int\(t0\) \[\d+,\d+\)/, out)
    assert_match(/logical and : Bool\(t1\)/, out)
  end

  def test_ir_prints_blocks_values_and_terminators
    out, err, code = run_luma("ir", EXAMPLE)
    assert_equal 0, code
    assert_equal "", err
    assert_match(/^mir program \(main = s\d+\)$/, out)
    assert_match(/^  bb0 \(entry\):$/, out)
    assert_match(/^    v\d+ = call gcd#s0\(v\d+, v\d+\) : Int$/, out)
    assert_match(/^    branch v\d+, bb\d+, bb\d+$/, out)
    assert_match(/^    jump bb\d+$/, out)
    assert_match(/^    return v\d+$/, out)
    assert_match(/^    trap division-by-zero \(%\)$/, out)
  end

  def test_run_via_each_path_prints_the_same_value
    outs = %w[ast mir mir-interp].map { |via| run_luma("run", EXAMPLE, "--via", via) }
    assert_equal [["7\n", "", 0]] * 3, outs
  end

  def test_run_via_equals_form
    assert_equal ["7\n", "", 0], run_luma("run", EXAMPLE, "--via=mir")
  end

  def test_trap_is_reported_identically_on_every_path
    Dir.mktmpdir do |dir|
      path = File.join(dir, "trap.lm")
      File.write(path, "def main: Int\n  x = 0\n  10 / x\nend\n")
      results = %w[ast mir mir-interp].map { |via| run_luma("run", path, "--via", via) }
      assert_equal [1], results.map(&:last).uniq
      assert_equal 1, results.map { |r| r[1] }.uniq.length, "同じ診断(code・位置・メッセージ)"
      assert_match(%r{trap\.lm:3:3: error\[LUMA-R001\]: division by zero \(/\)}, results.first[1])
    end
  end

  def test_unsupported_syntax_gets_h001_and_exit_2_on_hir_ir_and_run
    Dir.mktmpdir do |dir|
      path = File.join(dir, "str.lm")
      File.write(path, "def main: Int\n  s = to_bytes(\"a\")\n  1\nend\n")
      [["hir", path], ["ir", path], ["run", path, "--via", "mir"]].each do |args|
        out, err, code = run_luma(*args)
        assert_equal 2, code, args.inspect
        assert_equal "", out
        assert_match(/str\.lm:2:\d+: error\[LUMA-H001\]/, err)
      end
    end
  end

  def test_type_errors_are_reported_before_lowering
    Dir.mktmpdir do |dir|
      path = File.join(dir, "bad.lm")
      File.write(path, "def main: Int\n  true + 1\nend\n")
      _out, err, code = run_luma("ir", path)
      assert_equal 2, code
      assert_match(/error\[LUMA-T001\]/, err)
    end
  end

  def test_unknown_via_is_a_usage_error
    _out, err, code = run_luma("run", EXAMPLE, "--via", "jit")
    assert_equal 2, code
    assert_match(/unknown --via value: jit/, err)
  end

  def test_default_run_is_unchanged
    assert_equal ["7\n", "", 0], run_luma("run", EXAMPLE)
  end

  def test_expression_program_runs_via_mir
    assert_equal ["7\n", "", 0], run_luma("run", "examples/arithmetic.lm", "--via", "mir")
  end
end
