# frozen_string_literal: true

require "minitest/autorun" unless defined?(Minitest::Test)
require "test_helper"
require "tmpdir"
require "json"
require "block_helpers"

# Issue #23: CLI(別プロセス、--disable-gems)。値はstdout、診断はstderr、終了コードは成功0・trap1・コンパイル不正2。
# 根拠: compiler_blueprint 3.6(items.each do |item| ... end)、10節、ADR 0021。
class BlockCLITest < Minitest::Test
  include LumaTestHelper
  include BlockHelpers

  def with_file(text, name = "p.lm")
    Dir.mktmpdir do |dir|
      path = File.join(dir, name)
      File.write(path, text)
      yield path, dir
    end
  end

  def run_text(text, *args) = with_file(text) { |path, _| run_luma(*args, path) }

  def test_example_runs_and_survives_gc_stress
    path = File.join(ROOT, "examples/blocks.lm")
    assert_equal ["146\n", "", 0], run_luma("run", path)
    out, err, code = run_luma("run", path, "--gc-stress")
    assert_equal ["146\n", "", 0], [out, err.lines.grep_v(/\Agc/).join, code]
  end

  def test_each_do_block_runs_through_the_cli
    text = main_of("items = [1, 2, 3]\nsum = 0\nitems.each do |item|\n  sum = sum + item\nend\nsum")
    assert_equal ["6\n", "", 0], run_text(text, "run")
  end

  def test_ast_json_shows_the_do_block
    out, _err, code = run_text(with_blocks("times(1) do |i|\n  ()\nend\n0"), "ast", "--json")
    assert_equal 0, code
    assert_includes out, '"type": "DoBlock"'
    assert_includes out, '"type": "BlockParam"'
  end

  def test_return_and_try_in_a_block_are_compile_errors
    out, err, code = run_text(with_blocks("0", "def f: Int\n  times(1) do |i|\n    return 1\n  end\n  0\nend\n"), "run")
    assert_equal ["", 2], [out, code]
    assert_match(/error\[LUMA-T042\]/, err)
    extra = "def f: Result[Int, String]\n  times(1) do |i|\n    y = try(Ok(1))\n  end\n  Ok(0)\nend\n"
    out, err, code = run_text(with_blocks("0", extra), "run")
    assert_equal ["", 2], [out, code]
    assert_match(/error\[LUMA-T020\]/, err)
  end

  def test_shadowing_warning_is_printed_but_the_program_runs
    text = main_of("x = 3\ntimes(1) do |x|\n  y = x\nend\nx").then { |m| "#{TIMES}#{m}" }
    out, err, code = run_text(text, "run")
    assert_equal ["3\n", 0], [out, code]
    assert_match(/warning\[LUMA-W003\]/, err)
  end

  def test_trap_inside_a_block_is_reported_with_exit_code_one
    out, err, code = run_text(with_blocks("times(2) do |i|\n  x = 1 / i\nend\n0"), "run")
    assert_equal ["", 1], [out, code]
    assert_match(/error\[LUMA-R001\]/, err)
  end

  def test_build_exec_and_disasm_round_trip
    with_file(File.read(File.join(ROOT, "examples/blocks.lm"))) do |path, dir|
      lbc = File.join(dir, "p.lbc")
      assert_equal ["", "", 0], run_luma("build", path, "-o", lbc)
      assert_equal ["146\n", "", 0], run_luma("exec", lbc)
      out, _err, code = run_luma("disasm", lbc)
      assert_equal 0, code
      %w[MAKE_BLOCK BLOCK_END CALL_BLOCK ARRAY_LEN].each { |op| assert_includes out, op }
      assert_includes out, "block_type 0: Fn[Int,Unit]"
    end
  end

  def test_exec_rejects_a_forged_block_region
    with_file(File.read(File.join(ROOT, "examples/blocks.lm"))) do |path, dir|
      lbc = File.join(dir, "p.lbc")
      run_luma("build", path, "-o", lbc)
      document = JSON.parse(File.read(lbc))
      index = document["instructions"].index { |i| i["op"] == "BLOCK_END" }
      document["instructions"][index] = { "op" => "RETURN", "operand" => nil, "span" => nil }
      File.write(lbc, JSON.generate(document))
      _out, err, code = run_luma("exec", lbc)
      assert_equal 2, code
      assert_match(/LUMA-V0(17|02)/, err)
    end
  end
end
