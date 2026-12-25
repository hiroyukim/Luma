# frozen_string_literal: true

require "minitest/autorun" unless defined?(Minitest::Test)
require "test_helper"
require "tmpdir"

# Issue #39 受け入れ条件1・5・6(luma hir / luma ir / luma run --via が defer で動く。gc-stress。範囲外はH001)。
# 根拠: compiler_blueprint 10節、ADR 0027・0048。別プロセスで、stdout・stderr・終了コードを確かめる。
class IRDeferCLIM8Test < Minitest::Test
  include LumaTestHelper

  EXAMPLE = "examples/mir_defer.lm"
  VIAS = %w[ast mir mir-interp ssa ssa-interp opt opt-interp].freeze

  def test_hir_prints_defer_with_its_captures
    out, err, code = run_luma("hir", EXAMPLE)
    assert_equal [0, ""], [code, err]
    assert_match(/^\s+defer\(captures: h#s\d+\) : Unit\(t2\)/, out)
    assert_match(/^\s+defer\(captures: acc#s\d+, x#s\d+\) : Unit\(t2\)/, out)
  end

  def test_ir_prints_the_registration_and_the_body_functions
    out, err, code = run_luma("ir", EXAMPLE)
    assert_equal [0, ""], [code, err]
    assert_match(/^    v\d+ = resource_op open v\d+ : Int$/, out)
    assert_match(/^    v\d+ = defer_push work\$defer1#s\d+\(v\d+\) : Unit$/, out)
    assert_match(/^function work\$defer3#s\d+\(.*\) -> Unit \[defer-body\]$/, out)
  end

  def test_ssa_and_opt_pass_the_verifier_and_keep_the_pushes
    %w[--ssa --opt].each do |flag|
      out, err, code = run_luma("ir", EXAMPLE, flag)
      assert_equal [0, ""], [code, err], flag
      assert_equal 3, out.scan("= defer_push ").length, flag
    end
  end

  def test_every_via_prints_the_same_value_as_the_default_path
    default = run_luma("run", EXAMPLE)
    assert_equal ["1040214\n", "", 0], default
    outs = VIAS.map { |via| run_luma("run", EXAMPLE, "--via", via) }
    assert_equal [default] * VIAS.length, outs
  end

  def test_gc_stress_does_not_change_the_output
    default = run_luma("run", EXAMPLE)
    %w[mir mir-interp opt opt-interp].each do |via|
      assert_equal default, run_luma("run", EXAMPLE, "--via", via, "--gc-stress"), via
    end
  end

  def test_trap_in_the_body_is_reported_the_same_on_every_via
    Dir.mktmpdir do |dir|
      path = File.join(dir, "trap.lm")
      File.write(path,
                 "def w(z: Int): Int\n  defer do\n    t = 1 % z\n  end\n  10 / z\nend\ndef main: Int\n  w(0)\nend\n")
      results = VIAS.map { |via| run_luma("run", path, "--via", via) }
      assert_equal 1, results.uniq.length
      assert_equal ["", 1], [results.first[0], results.first[2]]
      assert_match(/trap\.lm:5:3: error\[LUMA-R001\]/, results.first[1])
      assert_match(/note: a deferred block also failed: LUMA-R001/, results.first[1])
    end
  end

  def test_out_of_scope_syntax_is_still_rejected_with_h001
    Dir.mktmpdir do |dir|
      path = File.join(dir, "block.lm")
      File.write(path, "def main: Int\n  sum = 0\n  a = [1]\n  a.each do |v|\n    sum = sum + v\n  end\n  sum\nend\n")
      [["hir", path], ["ir", path], ["run", path, "--via", "mir"]].each do |args|
        out, err, code = run_luma(*args)
        assert_equal [2, ""], [code, out], args.inspect
        assert_match(/block\.lm:4:3: error\[LUMA-H001\]/, err)
      end
    end
  end
end
