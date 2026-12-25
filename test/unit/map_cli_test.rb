# frozen_string_literal: true

require "minitest/autorun" unless defined?(Minitest::Test)
require "tmpdir"
require "map_helpers"
require "map_value_programs"

# Issue #52 受け入れ条件: CLI(別プロセス)。--gc-stress でも同じ結果、T069 は終了コード2、MIR対応は範囲外(H001)。
class MapCliTest < Minitest::Test
  include MapHelpers

  def test_cli_run_and_gc_stress_agree
    with_program(MapPrograms.source(MapValuePrograms::VALUES["remove then reinsert goes to the end"].first)) do |path|
      assert_equal ["2315\n", "", 0], run_luma("run", path)
      assert_equal ["2315\n", "", 0], run_luma("run", "--gc-stress", path)
    end
  end

  def test_cli_shows_an_empty_map_result
    with_program("Map[String, Int]()\n") do |path|
      assert_equal ["Map{}\n", "", 0], run_luma("run", path)
    end
  end

  def test_show_formats_a_map_in_insertion_order
    assert_equal "Map{\"b\" => 1, \"a\" => [2]}", Luma::Builtins.show({ "b" => 1, "a" => [2] })
  end

  def test_cli_reports_a_disallowed_key_type_and_exit_code_two
    with_program(main_of("Map[Bytes, Int]()\n0")) do |path|
      out, err, code = run_luma("run", path)
      assert_equal 2, code
      assert_equal "", out
      assert_includes err, "LUMA-T069"
    end
  end

  def test_ir_still_reports_h001_for_maps
    with_program(MapPrograms.source("m = Map[Int, Int]()\nm.len()\n")) do |path|
      out, err, code = run_luma("ir", path)
      assert_equal 2, code
      assert_equal "", out
      assert_includes err, "LUMA-H001"
    end
  end
end
