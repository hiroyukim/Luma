# frozen_string_literal: true

require "minitest/autorun" unless defined?(Minitest::Test)
require "map_helpers"

# Issue #52 受け入れ条件: 型検査(型引数・コンストラクタ・メソッドの規則違反)。根拠: ADR 0058 決定2、ADR 0061。
class MapMethodErrorsTest < Minitest::Test
  include MapHelpers

  def test_type_arguments_and_arguments_of_the_constructor
    assert_equal "LUMA-T024", code_of_source("Map[Int]()\n0")
    assert_equal "LUMA-T024", code_of_source("Map[Int, Int, Int]()\n0")
    assert_equal "LUMA-T024", code_of_source("Map()\n0")
    assert_equal "LUMA-T009", code_of_source("Map[Int, Int](1)\n0")
    assert_equal "LUMA-T044", code_of_source("Map[Int, Int]() do\n  0\nend\n0")
    assert_equal "LUMA-T024", error_of("def f(m: Map[Int]): Int\n  0\nend\ndef main: Int\n  0\nend\n").code
  end

  def test_map_is_a_reserved_type_name
    assert_equal "LUMA-T005", error_of("struct Map\n  x: Int\nend\ndef main: Int\n  0\nend\n").code
    assert_equal "LUMA-T005", error_of("def Map(x: Int): Int\n  x\nend\ndef main: Int\n  0\nend\n").code
  end

  def test_method_errors
    assert_equal "LUMA-T009", code_of_source("Map[Int, Int]().set(1)\n0")
    assert_equal "LUMA-T009", code_of_source("Map[Int, Int]().len(1)\n0")
    assert_equal "LUMA-T009", code_of_source("Map[Int, Int]().get()\n0")
    assert_equal "LUMA-T001", code_of_source("Map[Int, Int]().set(\"a\", 1)\n0")
    assert_equal "LUMA-T001", code_of_source("Map[Int, Int]().set(1, true)\n0")
    assert_equal "LUMA-T001", code_of_source("Map[String, Int]().has(1)\n0")
    assert_equal "LUMA-T001", code_of_source("Map[Int, Int]().remove(true)\n0")
    assert_equal "LUMA-T002", code_of_source("Map[Int, Int]().values()\n0")
    assert_equal "LUMA-T002", code_of_source("Map[Int, Int]().push(1)\n0")
    assert_equal "LUMA-T044", code_of_source("Map[Int, Int]().len() do\n  0\nend\n0")
  end

  def test_array_methods_are_not_maps_and_maps_are_not_arrays
    assert_equal "LUMA-T002", code_of_source("[1].has(1)\n0")
    assert_equal "LUMA-T001", code_of_source("m = Map[Int, Int]()\nm[0]\n")
  end

  def test_maps_cannot_be_compared_or_interpolated
    assert_equal "LUMA-T001", code_of_source("m = Map[Int, Int]()\nm == m\n0")
    assert_equal "LUMA-T001", code_of_source("m = Map[Int, Int]()\n\"\#{m}\"\n0")
  end

  def test_arity_error_span_is_the_call
    text = main_of("Map[Int, Int]().set(1)\n0")
    assert_equal "Map[Int, Int]().set(1)", text_at(text, error_of(text))
  end
end
