# frozen_string_literal: true

require "minitest/autorun" unless defined?(Minitest::Test)
require "enum_cli_helpers"
require "module_programs"
require "json"

# Issue #19 のCLI: 別プロセスで tokens/ast/run/build/exec し、stdout・stderr・終了コードを確認する。
# 根拠: compiler_blueprint 3.6節・12節(M7)、ADR 0023。
class ModuleCLITest < Minitest::Test
  include EnumCLIHelpers
  include ModulePrograms

  def test_example_program_runs
    out, err, status = run_luma("run", "examples/modules.lm")
    assert_equal 0, status, err
    assert_equal "#{PROGRAM_VALUE}\n", out
    assert_equal "", err
  end

  def test_tokens_shows_module_keyword_and_double_colon
    out, err, status = run_text("module App\nApp::f(1)\n", "tokens")
    assert_equal 0, status, err
    assert_match(/^MODULE\s+1:1 \[0,6\) "module"$/, out)
    assert_match(/^COLON_COLON\s+2:4 \[14,16\) "::"$/, out)
  end

  def test_ast_prints_module_and_qualified_call
    out, err, status = run_text(PROGRAM, "ast")
    assert_equal 0, status, err
    assert_includes out, "Module(Geometry, ["
    assert_includes out, "Call(Geometry::square, Var(x))"
  end

  def find_node(node, type)
    return node if node["type"] == type

    node["children"].filter_map { |child| find_node(child, type) }.first
  end

  def test_ast_json_has_module_node_with_defs_as_children
    out, err, status = run_text(UTIL, "ast", "--json")
    assert_equal 0, status, err
    mod = JSON.parse(out)["children"].first
    assert_equal "ModuleDef", mod["type"]
    assert_equal "Util", mod["name"]
    assert_equal "Def", mod["children"].first["type"]
    assert_equal "Geometry::square", find_node(mod, "Call")["name"]
  end

  def test_undefined_member_is_reported_with_position
    out, err, status = run_text("#{GEOMETRY}#{main_of('Geometry::cube(1)')}", "run")
    assert_equal 2, status
    assert_equal "", out
    assert_match(/prog\.lm:10:3: error\[LUMA-T047\]/, err)
  end

  def test_undefined_module_is_reported_with_position
    out, err, status = run_text(main_of("Nope::f(1)"), "run")
    assert_equal 2, status
    assert_equal "", out
    assert_match(/prog\.lm:2:3: error\[LUMA-T046\]/, err)
  end

  def test_build_and_exec_round_trip
    Dir.mktmpdir do |dir|
      lbc = File.join(dir, "prog.lbc")
      _, err, status = run_luma("build", "examples/modules.lm", "-o", lbc)
      assert_equal 0, status, err
      out, err, status = run_luma("exec", lbc)
      assert_equal 0, status, err
      assert_equal "#{PROGRAM_VALUE}\n", out
      out, = run_luma("disasm", lbc)
      assert_includes out, "function Geometry::square(Int): Int"
    end
  end
end
