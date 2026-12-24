# frozen_string_literal: true

require "minitest/autorun" unless defined?(Minitest::Test)
require "test_helper"
require "tmpdir"
require "json"

# Issue #14(Array)と Issue #24(.lbc): 配列型表を含む .lbc の build/exec/disasm と読込み時の拒否(別プロセス)。
# 根拠: ADR 0017(`array_types`、V014)、ADR 0015(形式の不正は LUMA-B004、意味の不正は Verifier)。
class ArrayLbcCLITest < Minitest::Test
  include LumaTestHelper

  PROGRAM = File.read(File.join(ROOT, "examples/arrays.lm"))
  TRAP_PROGRAM = "def main: Int\n  xs = [1, 2]\n  xs[2]\nend\n"

  def with_lbc(text)
    Dir.mktmpdir do |dir|
      src = File.join(dir, "prog.lm")
      lbc = File.join(dir, "prog.lbc")
      File.write(src, text)
      assert_equal 0, run_luma("build", src, "-o", lbc).last
      yield lbc
    end
  end

  def rewrite(lbc)
    doc = JSON.parse(File.read(lbc))
    yield doc
    File.write(lbc, JSON.generate(doc))
  end

  def test_build_exec_and_disasm_round_trip
    with_lbc(PROGRAM) do |lbc|
      assert_equal ["Array[Int]"], JSON.parse(File.read(lbc))["array_types"]
      assert_equal ["90\n", "", 0], run_luma("exec", lbc)
      out = run_luma("disasm", lbc).first
      assert_includes out, "NEW_ARRAY 0,3"
      assert_includes out, "array_type 0: Array[Int]"
    end
  end

  def test_exec_reports_range_trap_from_lbc
    with_lbc(TRAP_PROGRAM) do |lbc|
      _, err, code = run_luma("exec", lbc)
      assert_equal 1, code
      assert_match(/prog\.lm:3:3: error\[LUMA-R003\]/, err)
    end
  end

  def test_bad_array_type_table_is_rejected_by_the_verifier
    with_lbc(PROGRAM) do |lbc|
      rewrite(lbc) { |doc| doc["array_types"] = ["Array[Nope]"] }
      _, err, code = run_luma("exec", lbc)
      assert_equal 2, code
      assert_includes err, "LUMA-V014"
    end
  end

  def test_malformed_array_type_table_is_a_format_error
    with_lbc(PROGRAM) do |lbc|
      rewrite(lbc) { |doc| doc["array_types"] = "x" }
      _, err, code = run_luma("exec", lbc)
      assert_equal 2, code
      assert_includes err, "LUMA-B004"
    end
  end

  def test_file_without_array_types_key_still_loads
    with_lbc("def main: Int\n  1\nend\n") do |lbc|
      rewrite(lbc) { |doc| doc.delete("array_types") }
      assert_equal ["1\n", "", 0], run_luma("exec", lbc)
    end
  end
end
