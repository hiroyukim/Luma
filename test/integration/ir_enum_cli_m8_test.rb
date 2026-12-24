# frozen_string_literal: true

require "minitest/autorun" unless defined?(Minitest::Test)
require "test_helper"
require "tmpdir"

# Issue #34 受け入れ条件4・6・7(luma hir / luma ir / luma run --via が列挙型プログラムで動く、範囲外はH001、例)。
# 根拠: compiler_blueprint 10節(luma hir/ir)、ADR 0027・0039。別プロセスで、stdout・stderr・終了コードを確かめる。
class IREnumCLIM8Test < Minitest::Test
  include LumaTestHelper

  EXAMPLE = "examples/mir_enum.lm"
  VIAS = %w[ast mir mir-interp ssa ssa-interp opt opt-interp].freeze
  EXPECTED = 2_416 # area の合計 24 → 2400、find の添字 1 → 10、24 / 4 = 6

  def test_hir_prints_enum_types_constructors_and_cases
    out, err, code = run_luma("hir", EXAMPLE)
    assert_equal 0, code
    assert_equal "", err
    assert_match(/^types: .*, t4=Ref\[String\], t5=Ref\[Shape\], t6=/, out)
    assert_match(/^enums: Shape\(Circle\(Int\), Rect\(Int, Int\), Empty\); .*Option\[Int\]\(Some\(Int\), None\)/, out)
    assert_match(/variant_new Circle : Ref\[Shape\]\(t5\) \[\d+,\d+\)/, out)
    assert_match(/^\s+case : Int\(t0\)/, out)
    assert_match(/^\s+arm Rect\(w#s\d+, h#s\d+\) : Int\(t0\)/, out)
  end

  def test_ir_prints_enum_instructions
    out, err, code = run_luma("ir", EXAMPLE)
    assert_equal 0, code
    assert_equal "", err
    assert_match(/^    v\d+ = new_variant Circle, v\d+ : Ref\[Shape\]$/, out)
    assert_match(/^    v\d+ = new_variant Empty : Ref\[Shape\]$/, out)
    assert_match(/^    v\d+ = is_variant v\d+, Circle : Bool$/, out)
    assert_match(/^    v\d+ = variant_field v\d+, Rect\.1 : Int$/, out)
    assert_match(/^    v\d+ = new_variant Some, v\d+ : Ref\[Option\[Int\]\]$/, out)
    assert_match(/^    v\d+ = new_variant Err, v\d+ : Ref\[Result\[Int,String\]\]$/, out)
  end

  def test_ir_ssa_and_opt_pass_the_verifier_and_keep_used_enum_instructions
    out, err, code = run_luma("ir", EXAMPLE, "--ssa")
    assert_equal [0, ""], [code, err]
    assert_match(/new_variant/, out)
    assert_match(/phi \[/, out)
    out, err, code = run_luma("ir", EXAMPLE, "--opt")
    assert_equal [0, ""], [code, err]
    assert_match(/new_variant/, out)
    assert_match(/is_variant/, out)
    assert_match(/variant_field/, out)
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
      File.write(path,
                 "enum E\n  A(Int)\n  B\nend\ndef main: Int\n  case A(0)\n  in A(n)\n    5 / n\n  else\n    1\n  " \
                 "end\nend\n")
      results = VIAS.map { |via| run_luma("run", path, "--via", via) }
      assert_equal 1, results.uniq.length
      assert_equal ["", 1], [results.first[0], results.first[2]]
      assert_match(/trap\.lm:8:5: error\[LUMA-R001\]/, results.first[1])
    end
  end

  def test_try_is_still_rejected_with_h001
    Dir.mktmpdir do |dir|
      path = File.join(dir, "try.lm")
      File.write(path, "def g: Result[Int, String]\n  Ok(1)\nend\ndef f: Result[Int, String]\n  x = try(g())\n  " \
                       "Ok(x)\nend\n" \
                       "def main: Int\n  1\nend\n")
      [["hir", path], ["ir", path], ["run", path, "--via", "mir"], ["run", path, "--via", "opt-interp"]].each do |args|
        out, err, code = run_luma(*args)
        assert_equal [2, ""], [code, out], args.inspect
        assert_match(/try\.lm:5:7: error\[LUMA-H001\]/, err)
      end
    end
  end

  def test_unsupported_enum_payload_is_still_rejected_with_h001
    Dir.mktmpdir do |dir|
      path = File.join(dir, "bytes.lm")
      File.write(path, "enum B\n  Raw(Bytes)\n  No\nend\ndef main: Int\n  1\nend\n")
      [["hir", path], ["ir", path], ["run", path, "--via", "mir"]].each do |args|
        out, err, code = run_luma(*args)
        assert_equal [2, ""], [code, out], args.inspect
        assert_match(/bytes\.lm:2:7: error\[LUMA-H001\]/, err)
      end
    end
  end

  def test_default_run_path_is_unchanged_for_enum_programs
    out, err, code = run_luma("run", EXAMPLE)
    assert_equal ["#{EXPECTED}\n", "", 0], [out, err, code]
  end
end
