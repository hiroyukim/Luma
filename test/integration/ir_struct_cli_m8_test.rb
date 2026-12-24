# frozen_string_literal: true

require "minitest/autorun" unless defined?(Minitest::Test)
require "test_helper"
require "tmpdir"

# Issue #33 受け入れ条件4・6・7(luma hir / luma ir / luma run --via が構造体プログラムで動く、範囲外はH001、例)。
# 根拠: compiler_blueprint 10節(luma hir/ir)、ADR 0027・0035。別プロセスで、stdout・stderr・終了コードを確かめる。
class IRStructCLIM8Test < Minitest::Test
  include LumaTestHelper

  EXAMPLE = "examples/mir_struct.lm"
  VIAS = %w[ast mir mir-interp ssa ssa-interp opt opt-interp].freeze
  EXPECTED = 6_000 + 310 + 6 + 10 # total=6 → 6000、age 31 → 310、bytesize("世界")=6、scores[3]=10

  def test_hir_prints_struct_types_and_nodes
    out, err, code = run_luma("hir", EXAMPLE)
    assert_equal 0, code
    assert_equal "", err
    assert_match(/^types: .*, t4=Ref\[String\], t5=Ref\[User\], t6=Ref\[Array\[Int\]\], t7=Ref\[Team\]$/, out)
    assert_match(
      /^structs: User\(name: Ref\[String\], age: Int\); Team\(lead: Ref\[User\], scores: Ref\[Array\[Int\]\]\)$/, out
    )
    assert_match(/struct_new User : Ref\[User\]\(t5\) \[\d+,\d+\)/, out)
    assert_match(/field_get age : Int\(t0\)/, out)
  end

  def test_ir_prints_struct_instructions
    out, err, code = run_luma("ir", EXAMPLE)
    assert_equal 0, code
    assert_equal "", err
    assert_match(/^    v\d+ = new_struct v\d+, v\d+ : Ref\[User\]$/, out)
    assert_match(/^    v\d+ = new_struct v\d+, v\d+ : Ref\[Team\]$/, out)
    assert_match(/^    v\d+ = get_field v\d+, 1 \(age\) : Int$/, out)
  end

  def test_ir_ssa_and_opt_pass_the_verifier_and_keep_used_struct_instructions
    out, err, code = run_luma("ir", EXAMPLE, "--ssa")
    assert_equal [0, ""], [code, err]
    assert_match(/new_struct/, out)
    out, err, code = run_luma("ir", EXAMPLE, "--opt")
    assert_equal [0, ""], [code, err]
    assert_match(/new_struct/, out)
    assert_match(/get_field/, out)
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

  def test_trap_is_reported_identically_on_every_path
    Dir.mktmpdir do |dir|
      path = File.join(dir, "trap.lm")
      File.write(path, "struct P\n  x: Int\n  y: Int\nend\ndef main: Int\n  p = P.new(x: 1, y: 0)\n  p.x / p.y\nend\n")
      results = VIAS.map { |via| run_luma("run", path, "--via", via) }
      assert_equal 1, results.uniq.length
      assert_equal ["", 1], [results.first[0], results.first[2]]
      assert_match(/trap\.lm:7:3: error\[LUMA-R001\]/, results.first[1])
    end
  end

  def test_unsupported_struct_field_is_still_rejected_with_h001
    Dir.mktmpdir do |dir|
      path = File.join(dir, "bytes.lm")
      File.write(path, "struct B\n  data: Bytes\nend\ndef main: Int\n  1\nend\n")
      [["hir", path], ["ir", path], ["run", path, "--via", "mir"], ["run", path, "--via", "opt-interp"]].each do |args|
        out, err, code = run_luma(*args)
        assert_equal [2, ""], [code, out], args.inspect
        assert_match(/bytes\.lm:2:3: error\[LUMA-H001\]/, err)
      end
    end
  end
end
