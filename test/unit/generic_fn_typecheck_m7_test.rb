# frozen_string_literal: true

require "minitest/autorun" unless defined?(Minitest::Test)
require "generic_fn_programs"

# Issue #21・#16: ジェネリックな関数の型・単相化・型引数不一致の拒否。
# 根拠: compiler_blueprint 6節(235行)、ADR 0006 第3節、ADR 0016 第1節、ADR 0022。
class GenericFnTypecheckM7Test < Minitest::Test
  include GenericFnPrograms

  def main_type(text) = check(text).children.find { |c| c.node.name == "main" }.type

  def instance_names(text) = check(text).children.map { |c| c.node.name }

  # --- 型適用と戻り型(6節: 明示的な型パラメータ) ---

  def test_identity_takes_the_type_argument
    assert_equal :Int, main_type("#{ID}#{main_of('id[Int](3)')}")
    typed = check("#{ID}#{main_of("b = id[Bool](true)\n0")}")
    assert_equal :Bool, typed.children.first.children.first.children.first.children.first.type
  end

  def test_generic_result_types_follow_the_type_arguments
    type = lambda do |call|
      main = check("#{FNS}#{main_of("x = #{call}\n0")}").children.find { |c| c.node.name == "main" }
      main.children.first.children.first.children.first.type
    end
    assert_equal :"Option[Int]", type.call("wrap[Int](1)")
    assert_equal :"Option[Option[Int]]", type.call("wrap[Option[Int]](None)")
    assert_equal :"Result[Int,String]", type.call("ok_or[Int, String](None, \"e\")")
  end

  # --- 単相化: 型引数ごとに1つの特殊化(関数)を作る(235行) ---

  def test_each_type_argument_list_makes_one_specialization
    names = instance_names("#{ID}#{main_of("id[Int](1)\nid[Bool](true)\nid[Int](2)\n0")}")
    assert_equal ["main", "id[Int]", "id[Bool]"], names
  end

  def test_generic_template_itself_is_not_emitted
    refute_includes instance_names("#{ID}#{main_of('0')}"), "id"
  end

  def test_nested_instantiation_is_named_by_resolved_arguments
    names = instance_names("#{FNS}#{main_of('relay[Int](1)')}")
    assert_includes names, "relay[Int]"
    assert_includes names, "id[Int]"
  end

  def test_two_type_arguments_are_comma_separated_without_space
    assert_includes instance_names("#{FNS}#{main_of('first[Int, Bool](1, true)')}"), "first[Int,Bool]"
  end

  def test_specialization_creates_the_enum_instances_it_needs
    enums = check("#{FNS}#{main_of('unwrap_or[Int](wrap[Int](1), 0)')}").enums.map(&:first)
    assert_includes enums, "Option[Int]"
  end

  # --- 型引数不一致の拒否(受け入れ条件) ---

  def test_t001_argument_does_not_match_the_type_argument
    text = "#{ID}#{main_of('id[Int](true)')}"
    diag = error_of(text)
    assert_equal "LUMA-T001", diag.code
    assert_equal "true", span_text(text, diag)
  end

  def test_t001_result_does_not_match_the_use
    text = "#{ID}#{main_of("x: Int = id[Bool](true)\n0")}"
    assert_equal "LUMA-T001", error_of(text).code
  end

  def test_t001_two_arguments_must_agree_with_one_type_parameter
    text = "def same[T](a: T, b: T): T\n  a\nend\n#{main_of('same[Int](1, true)')}"
    assert_equal "LUMA-T001", error_of(text).code
  end

  def test_t024_wrong_number_of_type_arguments
    text = "#{FNS}#{main_of('first[Int](1, 2)')}"
    diag = error_of(text)
    assert_equal "LUMA-T024", diag.code
    assert_equal "first[Int](1, 2)", span_text(text, diag)
  end

  def test_t024_type_arguments_are_required
    text = "#{ID}#{main_of('id(3)')}"
    diag = error_of(text)
    assert_equal "LUMA-T024", diag.code
    assert_equal "id(3)", span_text(text, diag)
  end

  def test_t024_type_arguments_on_a_plain_function
    text = "def f(x: Int): Int\n  x\nend\n#{main_of('f[Int](1)')}"
    assert_equal "LUMA-T024", error_of(text).code
  end

  def test_t002_unknown_type_argument
    text = "#{ID}#{main_of('id[Nope](1)')}"
    diag = error_of(text)
    assert_equal "LUMA-T002", diag.code
    assert_equal "Nope", span_text(text, diag)
  end

  def test_t009_argument_count_is_still_checked
    assert_equal "LUMA-T009", error_of("#{ID}#{main_of('id[Int](1, 2)')}").code
  end

  # --- 添字と型適用の区別(ADR 0016 1) ---

  def test_t045_type_application_without_a_call
    text = "#{ID}#{main_of("f = id[Int]\n0")}"
    diag = error_of(text)
    assert_equal "LUMA-T045", diag.code
    assert_equal "id[Int]", span_text(text, diag)
  end

  def test_local_array_named_like_a_type_is_still_indexed
    check(main_of("xs: Array[Int] = [1, 2]\nxs[0]"))
  end
end
