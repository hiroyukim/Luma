# frozen_string_literal: true

require "minitest/autorun" unless defined?(Minitest::Test)
require "enum_cli_helpers"
require "interface_programs"
require "interface_io_programs"
require "json"

# Issue #22 のCLI: 別プロセスで tokens/ast/run/build/exec し、stdout・stderr・終了コードを確認する。
# 根拠: compiler_blueprint 3.6節・9節・12節(M7)、ADR 0026。
class InterfaceCLITest < Minitest::Test
  include EnumCLIHelpers
  include InterfacePrograms
  include InterfaceIoPrograms

  def test_example_program_runs
    out, err, status = run_luma("run", "examples/interfaces.lm")
    assert_equal 0, status, err
    assert_equal "#{IO_VALUE}\n", out
    assert_equal "", err
  end

  def test_tokens_shows_keywords
    out, err, status = run_text("interface R\nend\nimpl R for T\nend\n", "tokens")
    assert_equal 0, status, err
    assert_match(/^INTERFACE\s+1:1 \[0,9\) "interface"$/, out)
    assert_match(/^IMPL\s+3:1 /, out)
  end

  def test_ast_prints_interface_and_impl
    out, err, status = run_text("#{SHAPE}#{RECT}", "ast")
    assert_equal 0, status, err
    assert_includes out, "Interface(Shape, [Sig(area, [], Int)"
    assert_includes out, "Impl(Shape, Rect, [Def(area"
  end

  def test_ast_json_nodes
    out, err, status = run_text("#{SHAPE}#{RECT}", "ast", "--json")
    assert_equal 0, status, err
    children = JSON.parse(out)["children"]
    assert_equal(%w[InterfaceDef StructDef ImplDef], children.map { |c| c["type"] })
    assert_equal "Shape", children[0]["name"]
    assert_equal(%w[MethodSig MethodSig], children[0]["children"].map { |c| c["type"] })
    assert_equal "Shape", children[2]["interface"]
  end

  def test_missing_method_is_reported_with_position
    impl = "impl Shape for Rect\n  def area: Int\n    1\n  end\nend\n"
    text = "#{SHAPE}struct Rect\n  w: Int\nend\n#{impl}#{main_of('0')}"
    out, err, status = run_text(text, "run")
    assert_equal 2, status
    assert_equal "", out
    assert_match(/prog\.lm:\d+:1: error\[LUMA-T064\].*scale/, err)
  end

  def test_build_and_exec_round_trip
    Dir.mktmpdir do |dir|
      lbc = File.join(dir, "prog.lbc")
      _, err, status = run_luma("build", "examples/interfaces.lm", "-o", lbc)
      assert_equal 0, status, err
      out, err, status = run_luma("exec", lbc)
      assert_equal 0, status, err
      assert_equal "#{IO_VALUE}\n", out
      out, = run_luma("disasm", lbc)
      assert_includes out, "function Source@Reader.read(Source, Int)"
    end
  end
end
