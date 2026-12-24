# frozen_string_literal: true

require "minitest/autorun" unless defined?(Minitest::Test)
require "test_helper"
require "tmpdir"
require "json"

# Issue #14(構造体): CLI(別プロセス、--disable-gems)。根拠: compiler_blueprint 3.6、10節、ADR 0013。
class StructCLITest < Minitest::Test
  include LumaTestHelper

  PROGRAM = <<~LUMA
    struct User
      name: String
      age: Int
    end
    def main: Int
      u = User.new(name: "A", age: 20)
      u.age + bytesize(u.name)
    end
  LUMA

  def run_text(text, *args)
    Dir.mktmpdir do |dir|
      path = File.join(dir, "prog.lm")
      File.write(path, text)
      return run_luma(*args, path)
    end
  end

  def test_run_prints_value
    assert_equal ["21\n", "", 0], run_text(PROGRAM, "run")
  end

  def test_example_file_runs
    out, err, code = run_luma("run", File.join(ROOT, "examples/structs.lm"))
    assert_equal ["", 0], [err, code]
    assert_equal "36\n", out
  end

  def test_trace_shows_struct_instructions
    _out, err, code = run_text(PROGRAM, "run", "--trace")
    assert_equal 0, code
    assert_includes err, "NEW_STRUCT 0"
    assert_includes err, "GET_FIELD 0,1"
  end

  def test_ast_json_has_struct_nodes
    out, _err, code = run_text(PROGRAM, "ast", "--json")
    assert_equal 0, code
    types = JSON.parse(out)["children"].map { |c| c["type"] }
    assert_equal %w[StructDef Def], types
  end

  def test_tokens_show_struct_and_dot
    out, _err, code = run_text("struct A\nend\nx.y\n", "tokens")
    assert_equal 0, code
    names = out.lines.map { |l| l.split.first }
    assert_includes names, "STRUCT"
    assert_includes names, "DOT"
  end

  def test_type_error_reports_code_and_position
    text = PROGRAM.sub("age: 20", 'age: "x"')
    out, err, code = run_text(text, "run")
    assert_equal ["", 2], [out, code]
    assert_match(/prog\.lm:6:\d+: error\[LUMA-T001\]/, err)
  end

  def test_missing_field_diagnostic
    out, err, code = run_text(PROGRAM.sub(", age: 20", ""), "run")
    assert_equal ["", 2], [out, code]
    assert_match(/error\[LUMA-T014\]/, err)
  end

  def test_trap_exit_code
    text = "struct P\n  x: Int\nend\ndef main: Int\n  P.new(x: 1 / 0).x\nend\n"
    out, err, code = run_text(text, "run")
    assert_equal ["", 1], [out, code]
    assert_match(/error\[LUMA-R001\]/, err)
  end
end
