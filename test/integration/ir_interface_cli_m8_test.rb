# frozen_string_literal: true

require "minitest/autorun" unless defined?(Minitest::Test)
require "test_helper"
require "tmpdir"

# Issue #42 受け入れ条件1〜4(luma hir / luma ir / luma run --via が interface/impl で動く、範囲外はH001)。
# 根拠: compiler_blueprint 3.3節・10節、ADR 0026・0050。別プロセスで、stdout・stderr・終了コードを確かめる。
class IRInterfaceCLIM8Test < Minitest::Test
  include LumaTestHelper

  EXAMPLE = "examples/mir_interface.lm"
  VIAS = %w[ast mir mir-interp ssa ssa-interp opt opt-interp].freeze
  EXPECTED = 12 + 24 + 30 # area + scale(2) + weight(Big(30))

  def test_hir_prints_the_method_functions_and_calls
    out, err, code = run_luma("hir", EXAMPLE)
    assert_equal [0, ""], [code, err]
    assert_match(/^function Rect@Shape\.area#s\d+\(self#s\d+: Ref\[Rect\]\)/, out)
    assert_match(/^function Tag@Weight\.weight#s\d+\(self#s\d+: Ref\[Tag\]\)/, out)
    assert_match(/call Rect@Shape\.scale#s\d+ : Int\(/, out)
  end

  def test_ir_ssa_and_opt_name_the_methods
    ["", "--ssa", "--opt"].each do |flag|
      out, err, code = run_luma(*["ir", EXAMPLE, flag].reject(&:empty?))
      assert_equal [0, ""], [code, err], flag
      assert_match(/^function Rect@Shape\.area#s\d+\(/, out)
    end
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

  def test_default_run_path_is_unchanged
    assert_equal ["#{EXPECTED}\n", "", 0], run_luma("run", EXAMPLE)
  end

  def test_trap_in_a_method_is_reported_identically_on_every_path
    Dir.mktmpdir do |dir|
      path = File.join(dir, "trap.lm")
      File.write(path, "interface D\n  def by(d: Int): Int\nend\nstruct N\n  v: Int\nend\n" \
                       "impl D for N\n  def by(d: Int): Int\n    self.v / d\n  end\nend\n" \
                       "def main: Int\n  N.new(v: 1).by(0)\nend\n")
      results = VIAS.map { |via| run_luma("run", path, "--via", via) }
      assert_equal 1, results.uniq.length
      assert_equal ["", 1], [results.first[0], results.first[2]]
      assert_match(/trap\.lm:9:5: error\[LUMA-R001\]/, results.first[1])
    end
  end

  def test_bytes_contract_is_h001_on_the_mir_path
    out, err, code = run_luma("hir", "examples/interfaces.lm")
    assert_equal [2, ""], [code, out]
    assert_match(/interfaces\.lm:\d+:\d+: error\[LUMA-H001\]/, err)
  end
end
