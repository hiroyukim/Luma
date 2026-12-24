# frozen_string_literal: true

require "minitest/autorun" unless defined?(Minitest::Test)
require "test_helper"
require "tmpdir"

# Issue #31 受け入れ条件5・7(luma hir / luma ir / luma run --via が文字列プログラムで動く、例と診断)。
# 根拠: compiler_blueprint 10節(luma hir/ir)、ADR 0027・0030。別プロセスで、stdout・stderr・終了コードを確かめる。
class IRStringCLIM8Test < Minitest::Test
  include LumaTestHelper

  EXAMPLE = "examples/mir_string.lm"
  VIAS = %w[ast mir mir-interp ssa ssa-interp opt opt-interp].freeze

  def test_hir_prints_string_types_and_nodes
    out, err, code = run_luma("hir", EXAMPLE)
    assert_equal 0, code
    assert_equal "", err
    assert_match(/^types: t0=Int, t1=Bool, t2=Unit, t3=Never, t4=Ref\[String\]$/, out)
    assert_match(/^function label#s0\(n#s\d+: Int, big#s\d+: Bool\) -> Ref\[String\]\(t4\)$/, out)
    assert_match(/interp : Ref\[String\]\(t4\) \[\d+,\d+\)/, out)
    assert_match(/const "small " : Ref\[String\]\(t4\)/, out)
    assert_match(/builtin bytesize : Int\(t0\)/, out)
  end

  def test_ir_prints_heap_instructions
    out, err, code = run_luma("ir", EXAMPLE)
    assert_equal 0, code
    assert_equal "", err
    assert_match(/^    v\d+ = new_string "small " : Ref\[String\]$/, out)
    assert_match(/^    v\d+ = to_s v\d+ : Ref\[String\]$/, out)
    assert_match(/^    v\d+ = concat v\d+, v\d+ : Ref\[String\]$/, out)
    assert_match(/^    v\d+ = str_measure scalar_count v\d+ : Int$/, out)
  end

  def test_ir_ssa_and_opt_show_ref_phi_and_pass_the_verifier
    out, err, code = run_luma("ir", EXAMPLE, "--ssa")
    assert_equal 0, code
    assert_equal "", err
    assert_match(/^    v\d+ = phi \[bb\d+: v\d+, bb\d+: v\d+\] : Ref\[String\]$/, out)
    _out, err, code = run_luma("ir", EXAMPLE, "--opt")
    assert_equal [0, ""], [code, err]
  end

  def test_every_via_prints_the_same_value
    outs = VIAS.map { |via| run_luma("run", EXAMPLE, "--via", via) }
    assert_equal [["#{expected_value}\n", "", 0]] * VIAS.length, outs
  end

  def expected_value
    s = ""
    3.times { |i| s = "#{s}[#{i > 1 ? "大きい数 #{i * 5}" : "small #{i * 5}"}]" }
    (s.bytesize * 1000) + s.length
  end

  def test_gc_stress_does_not_change_the_output_on_each_via
    %w[mir mir-interp opt opt-interp].each do |via|
      assert_equal ["#{expected_value}\n", "", 0], run_luma("run", EXAMPLE, "--via", via, "--gc-stress"), via
    end
  end

  def test_gc_stats_on_mir_interp_reports_collections_to_stderr
    out, err, code = run_luma("run", EXAMPLE, "--via", "mir-interp", "--gc-stress", "--gc-stats")
    assert_equal 0, code
    assert_equal "#{expected_value}\n", out
    assert_match(/^gc: allocations=(\d+) collections=\1 /, err)
    assert_match(/^gc\[0\]: before=/, err)
  end

  def test_string_expression_program_prints_the_string_on_every_via
    Dir.mktmpdir do |dir|
      path = File.join(dir, "expr.lm")
      File.write(path, "\"v=\#{1 + 2}, \#{true}\"\n")
      outs = VIAS.map { |via| run_luma("run", path, "--via", via) }
      assert_equal [["v=3, true\n", "", 0]] * VIAS.length, outs
    end
  end

  def test_trap_in_interpolation_is_reported_identically_on_every_path
    Dir.mktmpdir do |dir|
      path = File.join(dir, "trap.lm")
      File.write(path, "def main: Int\n  z = 0\n  bytesize(\"a\#{1 / z}\")\nend\n")
      results = VIAS.map { |via| run_luma("run", path, "--via", via) }
      assert_equal 1, results.uniq.length
      assert_equal ["", 1], [results.first[0], results.first[2]]
      assert_match(%r{trap\.lm:3:16: error\[LUMA-R001\]: division by zero \(/\)}, results.first[1])
    end
  end

  def test_bytes_are_still_rejected_with_h001
    Dir.mktmpdir do |dir|
      path = File.join(dir, "bytes.lm")
      File.write(path, "def main: Int\n  b = to_bytes(\"a\")\n  1\nend\n")
      [["hir", path], ["ir", path], ["run", path, "--via", "mir"], ["run", path, "--via", "opt-interp"]].each do |args|
        out, err, code = run_luma(*args)
        assert_equal [2, ""], [code, out], args.inspect
        assert_match(/bytes\.lm:2:7: error\[LUMA-H001\]/, err)
      end
    end
  end
end
