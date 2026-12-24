# frozen_string_literal: true

require "minitest/autorun" unless defined?(Minitest::Test)
require "test_helper"
require "tmpdir"

# Issue #32 受け入れ条件4・6・7(luma hir / luma ir / luma run --via が配列プログラムで動く、範囲外はH001、例)。
# 根拠: compiler_blueprint 10節(luma hir/ir)、ADR 0027・0033。別プロセスで、stdout・stderr・終了コードを確かめる。
class IRArrayCLIM8Test < Minitest::Test
  include LumaTestHelper

  EXAMPLE = "examples/mir_array.lm"
  VIAS = %w[ast mir mir-interp ssa ssa-interp opt opt-interp].freeze
  EXPECTED = 13_006 # (100 + 1 + 4 + 9 + 16) * 100 + bytesize("世界")

  def test_hir_prints_array_types_and_nodes
    out, err, code = run_luma("hir", EXAMPLE)
    assert_equal 0, code
    assert_equal "", err
    assert_match(/^types: .*, t4=Ref\[String\], t5=Ref\[Array\[Int\]\], t6=Ref\[Array\[String\]\]$/, out)
    assert_match(/^function squares#s0\(n#s\d+: Int\) -> Ref\[Array\[Int\]\]\(t5\)$/, out)
    assert_match(/array_lit : Ref\[Array\[String\]\]\(t6\) \[\d+,\d+\)/, out)
    assert_match(/array_push : Unit\(t2\)/, out)
    assert_match(/index : Int\(t0\)/, out)
  end

  def test_ir_prints_array_instructions
    out, err, code = run_luma("ir", EXAMPLE)
    assert_equal 0, code
    assert_equal "", err
    assert_match(/^    v\d+ = new_array : Ref\[Array\[Int\]\]$/, out)
    assert_match(/^    v\d+ = new_array v\d+, v\d+, v\d+ : Ref\[Array\[String\]\]$/, out)
    assert_match(/^    v\d+ = array_push v\d+, v\d+ : Unit$/, out)
    assert_match(/^    v\d+ = array_set v\d+, v\d+, v\d+ : Unit$/, out)
    assert_match(/^    v\d+ = array_get v\d+, v\d+ : Int$/, out)
  end

  def test_ir_ssa_and_opt_pass_the_verifier_and_keep_array_effects
    out, err, code = run_luma("ir", EXAMPLE, "--ssa")
    assert_equal [0, ""], [code, err]
    assert_match(/array_push/, out)
    out, err, code = run_luma("ir", EXAMPLE, "--opt")
    assert_equal [0, ""], [code, err]
    assert_match(/array_push/, out)
    assert_match(/array_set/, out)
    assert_match(/array_get/, out)
  end

  def test_every_via_prints_the_same_value
    outs = VIAS.map { |via| run_luma("run", EXAMPLE, "--via", via) }
    assert_equal [["#{EXPECTED}\n", "", 0]] * VIAS.length, outs
  end

  def test_gc_stress_does_not_change_the_output_on_each_via
    %w[mir mir-interp opt opt-interp].each do |via|
      assert_equal ["#{EXPECTED}\n", "", 0], run_luma("run", EXAMPLE, "--via", via, "--gc-stress"), via
    end
  end

  def test_gc_stats_on_mir_interp_reports_collections_to_stderr
    out, err, code = run_luma("run", EXAMPLE, "--via", "mir-interp", "--gc-stress", "--gc-stats")
    assert_equal 0, code
    assert_equal "#{EXPECTED}\n", out
    assert_match(/^gc: allocations=(\d+) collections=\1 /, err)
  end

  def test_array_expression_program_prints_the_array_on_every_via
    Dir.mktmpdir do |dir|
      path = File.join(dir, "expr.lm")
      File.write(path, "[[1], [2, 3]]\n")
      outs = VIAS.map { |via| run_luma("run", path, "--via", via) }
      assert_equal 1, outs.uniq.length
      assert_equal ["[[1], [2, 3]]\n", "", 0], outs.first
    end
  end

  def test_out_of_range_trap_is_reported_identically_on_every_path
    Dir.mktmpdir do |dir|
      path = File.join(dir, "trap.lm")
      File.write(path, "def main: Int\n  a = [1, 2]\n  x = a[2]\n  7\nend\n")
      results = VIAS.map { |via| run_luma("run", path, "--via", via) }
      assert_equal 1, results.uniq.length
      assert_equal ["", 1], [results.first[0], results.first[2]]
      assert_match(/trap\.lm:3:7: error\[LUMA-R003\]: array index 2 is out of range \(length 2\)/, results.first[1])
    end
  end

  def test_each_block_is_still_rejected_with_h001
    Dir.mktmpdir do |dir|
      path = File.join(dir, "each.lm")
      File.write(path, "def main: Int\n  sum = 0\n  a = [1]\n  a.each do |v|\n    sum = sum + v\n  end\n  sum\nend\n")
      [["hir", path], ["ir", path], ["run", path, "--via", "mir"], ["run", path, "--via", "opt-interp"]].each do |args|
        out, err, code = run_luma(*args)
        assert_equal [2, ""], [code, out], args.inspect
        assert_match(/each\.lm:4:3: error\[LUMA-H001\]/, err)
      end
    end
  end
end
