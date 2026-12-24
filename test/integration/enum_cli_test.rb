# frozen_string_literal: true

require "minitest/autorun" unless defined?(Minitest::Test)
require "test_helper"
require "tmpdir"
require "enum_cli_helpers"
require "json"

# Issue #16(列挙型・case/in): CLI(別プロセス、--disable-gems)。診断はstderr、終了コードは成功0・trap1・コンパイル不正2。
# 根拠: compiler_blueprint 3.6、10節、ADR 0016・0018。
class EnumCLITest < Minitest::Test
  include EnumCLIHelpers

  def test_run_prints_value
    assert_equal ["24\n", "", 0], run_text(PROGRAM, "run")
  end

  def test_example_file_runs_and_survives_gc_stress
    path = File.join(ROOT, "examples/enums.lm")
    out, err, code = run_luma("run", path)
    assert_equal ["", 0], [err, code]
    out2, err2, code2 = run_luma("run", path, "--gc-stress")
    assert_equal [out, "", 0], [out2, err2.lines.grep_v(/\Agc/).join, code2]
  end

  def test_trace_shows_enum_instructions
    _out, err, code = run_text(PROGRAM, "run", "--trace")
    assert_equal 0, code
    assert_includes err, "NEW_VARIANT 0,0"
    assert_includes err, "IS_VARIANT 0,0"
    assert_includes err, "GET_VARIANT_FIELD 0,0,0"
    assert_match(/=> \[Circle\(2\)\]/, err) # 値スタックに列挙型の値が見える
  end

  def test_trap_inside_arm_has_trap_status
    text = "enum E\n  A(Int)\nend\ndef main: Int\n  case A(0)\n  in A(n)\n    1 / n\n  end\nend\n"
    out, err, code = run_text(text, "run")
    assert_equal ["", 1], [out, code]
    assert_match(/error\[LUMA-R001\]/, err)
  end

  def test_ast_json_has_case_nodes
    out, _err, code = run_text(PROGRAM, "ast", "--json")
    assert_equal 0, code
    assert_includes out, '"type": "EnumDef"'
    assert_includes out, '"type": "Case"'
    assert_includes out, '"type": "Pattern"'
  end

  def test_build_exec_and_disasm_round_trip
    Dir.mktmpdir do |dir|
      src = File.join(dir, "prog.lm")
      lbc = File.join(dir, "prog.lbc")
      File.write(src, PROGRAM)
      _out, _err, code = run_luma("build", src, "-o", lbc)
      assert_equal 0, code
      assert_equal ["24\n", "", 0], run_luma("exec", lbc)
      out, _err, dcode = run_luma("disasm", lbc)
      assert_equal 0, dcode
      assert_includes out, "enum Shape(Circle(Int), Rect(Int, Int), Empty)"
      assert_includes out, "NEW_VARIANT 0,1"
    end
  end

  def test_corrupt_lbc_enum_table_is_rejected_with_v015
    Dir.mktmpdir do |dir|
      src = File.join(dir, "prog.lm")
      lbc = File.join(dir, "prog.lbc")
      File.write(src, PROGRAM)
      run_luma("build", src, "-o", lbc)
      doc = JSON.parse(File.read(lbc))
      doc["enums"][0]["variants"][0]["name"] = doc["enums"][0]["variants"][1]["name"]
      File.write(lbc, JSON.generate(doc))
      _out, err, code = run_luma("exec", lbc)
      assert_equal 2, code
      assert_includes err, "LUMA-V015"
    end
  end
end
