# frozen_string_literal: true

require "minitest/autorun" unless defined?(Minitest::Test)
require "enum_cli_helpers"
require "generic_fn_programs"

# Issue #21・#16 のCLI: 別プロセスで run/build/exec/ast し、stdout・stderr・終了コードを確認する。
# 根拠: compiler_blueprint 6節、ADR 0015(.lbc)、ADR 0022。
class GenericFnCLITest < Minitest::Test
  include EnumCLIHelpers
  include GenericFnPrograms

  def test_run_prints_the_value
    out, err, status = run_text("#{ID}#{main_of('id[Int](41) + 1')}", "run")
    assert_equal 0, status, err
    assert_equal "42\n", out
    assert_equal "", err
  end

  def test_example_program_runs
    out, err, status = run_luma("run", "examples/generics.lm")
    assert_equal 0, status, err
    assert_equal "42\n", out
  end

  def test_type_argument_mismatch_is_reported_with_position
    out, err, status = run_text("#{ID}#{main_of('id[Int](true)')}", "run")
    assert_equal 2, status
    assert_equal "", out
    assert_match(/prog\.lm:5:11: error\[LUMA-T001\]/, err)
  end

  def test_missing_type_arguments_are_reported
    _, err, status = run_text("#{ID}#{main_of('id(3)')}", "run")
    assert_equal 2, status
    assert_match(/prog\.lm:5:3: error\[LUMA-T024\]/, err)
  end

  def test_ast_shows_type_arguments_as_children
    out, err, status = run_text(main_of("id[Int](3)\n"), "ast", "--json")
    assert_equal 0, status, err
    assert_match(/"type": ?"TypeRef"/, out)
  end

  def test_build_then_exec_runs_the_specializations
    Dir.mktmpdir do |dir|
      source = File.join(dir, "prog.lm")
      lbc = File.join(dir, "prog.lbc")
      File.write(source, "#{ID}#{main_of('id[Int](5) + bytesize(id[String]("ab"))')}")
      _, err, status = run_luma("build", source, "-o", lbc)
      assert_equal 0, status, err
      out, err, status = run_luma("exec", lbc)
      assert_equal 0, status, err
      assert_equal "7\n", out
    end
  end
end
