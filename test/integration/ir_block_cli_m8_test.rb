# frozen_string_literal: true

require "minitest/autorun" unless defined?(Minitest::Test)
require "test_helper"
require "tmpdir"
require "m8_block_programs"

# Issue #40 受け入れ条件5・6(luma hir / luma ir / luma run --via が do ブロックで動く。gc-stress。範囲外はH001)。
# 根拠: compiler_blueprint 10節、ADR 0021・0027・0052。別プロセスで、stdout・stderr・終了コードを確かめる。
class IRBlockCLIM8Test < Minitest::Test
  include LumaTestHelper

  EXAMPLE = "examples/blocks.lm"
  VIAS = %w[ast mir mir-interp ssa ssa-interp opt opt-interp].freeze

  def test_hir_prints_do_blocks_with_their_shared_locals
    out, err, code = run_luma("hir", EXAMPLE)
    assert_equal [0, ""], [code, err]
    assert_match(/do_block\(params: i#s\d+, captures: total#s\d+\) : Fn\[Int,Unit\]\(t\d+\)/, out)
    assert_match(/^\s+each : Unit\(t2\)/, out)
    assert_match(/block_call\(block#s\d+\)/, out)
  end

  def test_ir_prints_closures_and_their_body_functions
    out, err, code = run_luma("ir", EXAMPLE)
    assert_equal [0, ""], [code, err]
    assert_match(/^    v\d+ = make_block main\$block1#s\d+ : Fn\[Int,Unit\]$/, out)
    assert_match(/^    v\d+ = call_block v\d+\(v\d+\) : Unit$/, out)
    assert_match(/^    v\d+ = array_len v\d+ : Int$/, out)
    assert_match(/^function main\$block1#s\d+\(i#s\d+: Int\) -> Unit \[block-body\]$/, out)
  end

  def test_ssa_and_opt_pass_the_verifier_and_keep_the_calls
    %w[--ssa --opt].each do |flag|
      out, err, code = run_luma("ir", EXAMPLE, flag)
      assert_equal [0, ""], [code, err], flag
      assert_match(/= call_block /, out, flag)
    end
  end

  def test_every_via_prints_the_same_value_as_the_default_path
    default = run_luma("run", EXAMPLE)
    assert_equal ["146\n", "", 0], default
    outs = VIAS.map { |via| run_luma("run", EXAMPLE, "--via", via) }
    assert_equal [default] * VIAS.length, outs
  end

  def test_gc_stress_does_not_change_the_output
    default = run_luma("run", EXAMPLE)
    %w[mir mir-interp opt opt-interp].each do |via|
      assert_equal default, run_luma("run", EXAMPLE, "--via", via, "--gc-stress"), via
    end
  end

  def test_trap_in_a_block_is_reported_the_same_on_every_via
    Dir.mktmpdir do |dir|
      path = File.join(dir, "trap.lm")
      File.write(path,
                 "#{M8BlockPrograms::TIMES}def main: Int\n  times(3) do |i|\n    t = 10 / (2 - i)\n  end\n  0\nend\n")
      results = VIAS.map { |via| run_luma("run", path, "--via", via) }
      assert_equal 1, results.uniq.length
      assert_equal ["", 1], [results.first[0], results.first[2]]
      assert_match(/trap\.lm:10:9: error\[LUMA-R001\]/, results.first[1])
    end
  end

  # ブロックの中でも、範囲外(Hostの出力の組込み)は H001。位置はその呼出し。
  def test_out_of_scope_syntax_in_a_block_is_still_rejected_with_h001
    Dir.mktmpdir do |dir|
      path = File.join(dir, "host.lm")
      File.write(path, "def main: Int\n  a = [1]\n  a.each do |v|\n    host_write_line(\"x\")\n  end\n  1\nend\n")
      [["hir", path], ["ir", path], ["run", path, "--via", "mir"]].each do |args|
        out, err, code = run_luma(*args)
        assert_equal [2, ""], [code, out], args.inspect
        assert_match(/host\.lm:4:5: error\[LUMA-H001\]/, err)
      end
    end
  end
end
