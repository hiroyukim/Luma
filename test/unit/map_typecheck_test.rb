# frozen_string_literal: true

require "minitest/autorun" unless defined?(Minitest::Test)
require "map_helpers"

# Issue #52 受け入れ条件: 型検査(型・空のMap・キー型の拒否 T069)。根拠: ADR 0058 決定2、ADR 0061。
class MapTypecheckTest < Minitest::Test
  include MapHelpers

  # --- 型検査(ADR 0058 決定2 の表) ---
  def test_types_of_the_six_methods_and_the_empty_map
    assert_equal :"Map[Int,String]", type_of("Map[Int, String]()")
    assert_equal :Unit, type_of("Map[Int, String]().set(1, \"a\")")
    assert_equal :"Option[String]", type_of("Map[Int, String]().get(1)")
    assert_equal :Bool, type_of("Map[Int, String]().has(1)")
    assert_equal :Bool, type_of("Map[Int, String]().remove(1)")
    assert_equal :Int, type_of("Map[Int, String]().len()")
    assert_equal :"Array[Int]", type_of("Map[Int, String]().keys()")
    assert_equal :"Array[String]", type_of("Map[String, Int]().keys()")
    assert_equal :"Array[Bool]", type_of("Map[Bool, Int]().keys()")
  end

  def test_value_type_may_be_anything
    assert_equal :"Option[Map[Int,Int]]", type_of("Map[String, Map[Int, Int]]().get(\"a\")")
    assert_equal :"Option[Array[Int]]", type_of("Map[Int, Array[Int]]().get(1)")
    assert_equal :"Map[Int,Map[Int,Array[String]]]", type_of("Map[Int, Map[Int, Array[String]]]()")
  end

  def test_map_type_in_annotations
    ok = "def f(m: Map[Int, String]): Int\n  m.len()\nend\n" \
         "def main: Int\n  m: Map[Int, String] = Map[Int, String]()\n  f(m)\nend\n"
    assert_equal :Unit, Luma::TypeChecker.new.check(parse(ok)).type
  end

  def test_declared_type_must_match
    assert_equal "LUMA-T001", code_of_source("m: Map[Int, String] = Map[Int, Int]()\n0")
    assert_equal "LUMA-T001", code_of_source("m: Map[Int, String] = [1]\n0")
  end

  # キーは Int・String・Bool だけ(T069、Spanはキー型の記述)
  [["Bytes", "Map[Bytes, Int]"], ["Array[Int]", "Map[Array[Int], Int]"], ["Unit", "Map[Unit, Int]"],
   ["Map[Int, Int]", "Map[Map[Int, Int], Int]"], ["Option[Int]", "Map[Option[Int], Int]"]].each do |key, type|
    define_method("test_key_#{slug(key)}_is_rejected_with_t069_in_annotation") do
      text = "def f(m: #{type}): Int\n  0\nend\ndef main: Int\n  0\nend\n"
      diagnostic = error_of(text)
      assert_equal "LUMA-T069", diagnostic.code
      assert_equal key, text_at(text, diagnostic)
    end

    define_method("test_key_#{slug(key)}_is_rejected_with_t069_in_construction") do
      text = main_of("#{type}()\n0")
      diagnostic = error_of(text)
      assert_equal "LUMA-T069", diagnostic.code
      assert_equal key, text_at(text, diagnostic)
    end
  end

  def test_struct_and_enum_keys_are_rejected
    struct = "struct P\n  x: Int\nend\ndef main: Int\n  Map[P, Int]()\n  0\nend\n"
    assert_equal "LUMA-T069", error_of(struct).code
    enum = "enum Color\n  Red\n  Blue\nend\ndef main: Int\n  Map[Color, Int]()\n  0\nend\n"
    assert_equal "LUMA-T069", error_of(enum).code
  end

  def test_undefined_key_type_is_still_t002
    assert_equal "LUMA-T002", code_of_source("Map[Nope, Int]()\n0")
  end
end
