# frozen_string_literal: true

require "minitest/autorun" unless defined?(Minitest::Test)
require "test_helper"
require "tmpdir"
require "json"
require "defer_helpers"

# Issue #17: CLI(別プロセス、--disable-gems)。値はstdout、trapと付加された失敗(note)はstderr、終了コードは
# 成功0・trap1。.lbc の書出し・読込みでも同じ結果。根拠: compiler_blueprint 3.4、10節、ADR 0020。
class DeferCLITest < Minitest::Test
  include LumaTestHelper
  include DeferHelpers

  def with_file(text, name = "p.lm")
    Dir.mktmpdir do |dir|
      path = File.join(dir, name)
      File.write(path, text)
      yield path, dir
    end
  end

  def run_text(text, *args) = with_file(text) { |path, _| run_luma(*args, path) }

  def test_example_runs_and_survives_gc_stress
    path = File.join(ROOT, "examples/defer.lm")
    out, err, code = run_luma("run", path)
    assert_equal ["", 0], [err, code]
    refute_empty out
    out2, err2, code2 = run_luma("run", path, "--gc-stress")
    assert_equal [out, "", 0], [out2, err2.lines.grep_v(/\Agc/).join, code2]
  end

  def test_run_prints_value_after_defers
    assert_equal ["10021\n", "", 0],
                 run_text(defer_prog(ORDER, "log: Array[Int] = []\nr = work(log)\n" \
                                            "r * 1000 + log[0] * 100 + log[1] * 10 + log[2]"), "run")
  end

  def test_trap_with_attached_failure_prints_note_and_exits_one
    work = "def work(z: Int): Int\n  defer do\n    ignored = 1 % z\n  end\n  10 / z\nend\n"
    out, err, code = run_text(defer_prog(work, "work(0)"), "run")
    assert_equal ["", 1], [out, code]
    assert_match(%r{error\[LUMA-R001\]: division by zero \(/\)}, err)
    assert_match(/note: .*LUMA-R001.*division by zero \(%\)/, err)
  end

  def test_ast_json_shows_defer_node
    out, _err, code = run_text("def f: Unit\n  defer do\n    x = 1\n  end\nend\n", "ast", "--json")
    assert_equal 0, code
    assert_includes out, '"type": "Defer"'
  end

  def test_type_errors_exit_2_with_codes
    out, err, code = run_text("def f: Int\n  defer do\n    return 1\n  end\n  0\nend\ndef main: Int\n  f()\nend\n",
                              "run")
    assert_equal ["", 2], [out, code]
    assert_match(/error\[LUMA-T028\]/, err)
  end

  def test_build_exec_and_disasm_roundtrip
    text = defer_prog(TWO_RESOURCES, "work(5)")
    with_file(text) do |path, dir|
      lbc = File.join(dir, "p.lbc")
      assert_equal ["", "", 0], run_luma("build", path, "-o", lbc)
      ran = run_luma("run", path)
      assert_equal ["2\n", "", 0], ran
      assert_equal ran, run_luma("exec", lbc)
      out, _err, code = run_luma("disasm", lbc)
      assert_equal 0, code
      assert_includes out, "DEFER "
      assert_includes out, "DEFER_END"
      assert_includes out, "RES_OPEN"
    end
  end

  def test_exec_reports_attached_failure_for_lbc
    work = "def work(z: Int): Int\n  defer do\n    ignored = 1 % z\n  end\n  10 / z\nend\n"
    with_file(defer_prog(work, "work(0)")) do |path, dir|
      lbc = File.join(dir, "p.lbc")
      run_luma("build", path, "-o", lbc)
      _out, err, code = run_luma("exec", lbc)
      assert_equal 1, code
      assert_match(/note: .*LUMA-R001/, err)
    end
  end

  def test_exec_rejects_a_forged_defer_region_with_v016
    with_file(defer_prog(ORDER, "log: Array[Int] = []\nwork(log)\n0")) do |path, dir|
      lbc = File.join(dir, "p.lbc")
      run_luma("build", path, "-o", lbc)
      document = JSON.parse(File.read(lbc))
      first = document["instructions"].index { |i| i["op"] == "DEFER_END" }
      document["instructions"][first] = { "op" => "RETURN", "operand" => nil, "span" => nil }
      File.write(lbc, JSON.generate(document))
      _out, err, code = run_luma("exec", lbc)
      assert_equal 2, code
      assert_match(/LUMA-V0(16|02)/, err)
    end
  end
end
