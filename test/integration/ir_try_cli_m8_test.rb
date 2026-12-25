# frozen_string_literal: true

require "minitest/autorun" unless defined?(Minitest::Test)
require "test_helper"
require "tmpdir"

# Issue #38 受け入れ条件3・5(luma hir / luma ir / luma run --via が try で動く。範囲外はH001)。
# 根拠: compiler_blueprint 10節、ADR 0027・0041。別プロセスで、stdout・stderr・終了コードを確かめる。
class IRTryCLIM8Test < Minitest::Test
  include LumaTestHelper

  EXAMPLE = "examples/mir_try.lm"
  VIAS = %w[ast mir mir-interp ssa ssa-interp opt opt-interp].freeze

  def test_hir_prints_try
    out, err, code = run_luma("hir", EXAMPLE)
    assert_equal [0, ""], [code, err]
    assert_match(/^\s+try : Int\(t0\)/, out)
  end

  def test_ir_prints_the_branch_and_the_early_return
    out, err, code = run_luma("ir", EXAMPLE)
    assert_equal [0, ""], [code, err]
    assert_match(/^    v\d+ = is_variant v\d+, Ok : Bool$/, out)
    assert_match(/^    v\d+ = variant_field v\d+, Err\.0 : Ref\[String\]$/, out)
    assert_match(/^    v\d+ = new_variant Err, v\d+ : Ref\[Result\[Int,String\]\]$/, out)
    assert_match(/^    v\d+ = variant_field v\d+, Ok\.0 : Int$/, out)
  end

  def test_ssa_and_opt_pass_the_verifier
    %w[--ssa --opt].each do |flag|
      out, err, code = run_luma("ir", EXAMPLE, flag)
      assert_equal [0, ""], [code, err], flag
      assert_match(/is_variant/, out)
      assert_match(/new_variant Err/, out)
    end
  end

  def test_every_via_prints_the_same_value_as_the_default_path
    default = run_luma("run", EXAMPLE)
    assert_equal 0, default[2]
    outs = VIAS.map { |via| run_luma("run", EXAMPLE, "--via", via) }
    assert_equal [default] * VIAS.length, outs
  end

  def test_gc_stress_does_not_change_the_output
    default = run_luma("run", EXAMPLE)
    %w[mir mir-interp opt opt-interp].each do |via|
      assert_equal default, run_luma("run", EXAMPLE, "--via", via, "--gc-stress"), via
    end
  end

  def test_trap_after_try_is_reported_identically_on_every_path
    Dir.mktmpdir do |dir|
      path = File.join(dir, "trap.lm")
      File.write(path, "def g: Result[Int, String]\n  Ok(0)\nend\n" \
                       "def f: Result[Int, String]\n  Ok(5 / try(g()))\nend\n" \
                       "def main: Int\n  case f()\n  in Ok(v)\n    v\n  in Err(e)\n    0\n  end\nend\n")
      results = (VIAS + ["ast"]).map { |via| run_luma("run", path, "--via", via) }
      assert_equal 1, results.uniq.length
      assert_equal ["", 1], [results.first[0], results.first[2]]
      assert_match(/trap\.lm:5:6: error\[LUMA-R001\]/, results.first[1])
    end
  end

  def test_defer_is_still_rejected_with_h001
    Dir.mktmpdir do |dir|
      path = File.join(dir, "defer.lm")
      File.write(path, "def w(log: Array[Int]): Int\n  defer do\n    log.push(1)\n  end\n  10\nend\n" \
                       "def main: Int\n  log: Array[Int] = []\n  w(log)\nend\n")
      [["hir", path], ["ir", path], ["run", path, "--via", "mir"]].each do |args|
        out, err, code = run_luma(*args)
        assert_equal [2, ""], [code, out], args.inspect
        assert_match(/defer\.lm:2:3: error\[LUMA-H001\]/, err)
      end
    end
  end
end
