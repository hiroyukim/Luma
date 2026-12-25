# frozen_string_literal: true

require "minitest/autorun" unless defined?(Minitest::Test)
require "test_helper"
require "tmpdir"

# Issue #41 受け入れ条件1・2・4・5(luma hir / luma ir / luma run --via がジェネリクスの単相化結果で動く、範囲外はH001、上限はT022)。
# 根拠: compiler_blueprint 6節・10節、ADR 0022・0044。別プロセスで、stdout・stderr・終了コードを確かめる。
class IRGenericCLIM8Test < Minitest::Test
  include LumaTestHelper

  EXAMPLE = "examples/mir_generic.lm"
  VIAS = %w[ast mir mir-interp ssa ssa-interp opt opt-interp].freeze
  EXPECTED = 145 # id[Int](40) + bytesize("hé")=3 + unbox(Full(2)) + unbox(Empty, 100)

  def test_hir_prints_specialized_functions_and_the_monomorphized_enum
    out, err, code = run_luma("hir", EXAMPLE)
    assert_equal [0, ""], [code, err]
    assert_match(/^function id\[Int\]#s\d+\(/, out)
    assert_match(/^function id\[String\]#s\d+\(/, out)
    assert_match(/^function unbox\[Int\]#s\d+\(/, out)
    refute_match(/^function id#/, out)
    assert_match(/^enums: Box\[Int\]\(Full\(Int\), Empty\)/, out)
    assert_match(/call id\[Int\]#s\d+ : Int\(t0\)/, out)
  end

  def test_ir_ssa_and_opt_name_the_specializations
    ["", "--ssa", "--opt"].each do |flag|
      out, err, code = run_luma(*["ir", EXAMPLE, flag].reject(&:empty?))
      assert_equal [0, ""], [code, err], flag
      assert_match(/^function id\[String\]#s\d+\(x#s\d+: Ref\[String\]\) -> Ref\[String\]/, out)
      assert_match(/new_variant Full/, out)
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

  def test_trap_is_reported_identically_on_every_path
    Dir.mktmpdir do |dir|
      path = File.join(dir, "trap.lm")
      File.write(path, "def div_by[T](x: T, n: Int): Int\n  10 / n\nend\ndef main: Int\n  div_by[Int](1, 0)\nend\n")
      results = VIAS.map { |via| run_luma("run", path, "--via", via) }
      assert_equal 1, results.uniq.length
      assert_equal ["", 1], [results.first[0], results.first[2]]
      assert_match(/trap\.lm:2:3: error\[LUMA-R001\]/, results.first[1])
    end
  end

  def test_limit_diagnostic_stays_t022_on_the_mir_path
    Dir.mktmpdir do |dir|
      path = File.join(dir, "grow.lm")
      File.write(path, "def grow[T](x: T): Int\n  grow[Array[T]]([x])\nend\ndef main: Int\n  grow[Int](1)\nend\n")
      [["hir", path], ["ir", path], ["run", path, "--via", "mir"], ["run", path, "--via", "opt-interp"]].each do |args|
        out, err, code = run_luma(*args)
        assert_equal [2, ""], [code, out], args.inspect
        assert_match(/grow\.lm:\d+:\d+: error\[LUMA-T022\]/, err)
      end
    end
  end

  # #38(ADR 0041)のマージ後: ジェネリックな関数の中の `try` は単相化した実体ごとに下げられ、MIRで実行できる。
  def test_try_in_a_generic_function_runs_through_mir_after_merge_of_try
    Dir.mktmpdir do |dir|
      path = File.join(dir, "try.lm")
      File.write(path, "def lift[T, E](r: Result[T, E]): Result[T, E]\n  v = try(r)\n  Ok(v)\nend\n" \
                       "def main: Int\n  case lift[Int, String](Ok(6))\n  in Ok(v)\n    v\n  in Err(e)\n    0\n  " \
                       "end\nend\n")
      [["run", path, "--via", "mir"], ["run", path, "--via", "mir-interp"]].each do |args|
        assert_equal ["6\n", "", 0], run_luma(*args), args.inspect
      end
    end
  end

  def test_default_run_path_is_unchanged_for_generic_programs
    assert_equal ["#{EXPECTED}\n", "", 0], run_luma("run", EXAMPLE)
  end
end
