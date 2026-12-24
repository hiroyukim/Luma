# frozen_string_literal: true

require "minitest/autorun" unless defined?(Minitest::Test)
require "generic_programs"

# Issue #16(Option/Result・最小のジェネリクス単相化)の受け入れ条件: 型・期待型・診断のcodeとSpan。
# 根拠: compiler_blueprint 3.4(Option/Result)、235行(単相化の上限と診断)、ADR 0016 第3節(T022・T023)、ADR 0019。
class GenericTypecheckM6Test < Minitest::Test
  include GenericPrograms

  def type_of_main(body) = check(main_of(body)).children.first.type

  # ローカルの宣言・代入の右辺の型。
  def value_type(body) = check(main_of("#{body}\n0")).children.first.children.first.children.first.children.first.type

  # --- 型の記号(単相化された名前) ---

  def test_option_instance_type_name
    typed = check("#{OPTION_FNS}#{main_of('get(pick(true))')}")
    assert_equal :Int, typed.children.last.type
    assert_equal :"Option[Int]", value_type("x = Some(3)")
  end

  def test_result_instance_type_name_has_comma_without_space
    assert_equal :"Result[Int,String]", value_type("r: Result[Int, String] = Ok(1)")
    assert_equal :"Result[Bool,Option[Int]]", value_type("r: Result[Bool, Option[Int]] = Err(None)")
  end

  def test_array_of_generic_type_name
    assert_equal :"Array[Option[Int]]", value_type("xs: Array[Option[Int]] = []")
  end

  # --- 期待される型からのNoneの型(ADR 0019 暫定1) ---

  def test_none_takes_type_from_declaration_argument_return_and_field
    assert_equal :"Option[Int]", value_type("y: Option[Int] = None")
    ok = "def f(o: Option[Int]): Int\n  0\nend\n#{main_of('f(None)')}"
    assert_equal :Int, check(ok).children.last.type
    assert_includes check(ok).enums.map(&:first), "Option[Int]"
    ret = "def g: Option[String]\n  None\nend\n#{main_of('0')}"
    check(ret)
    field = "struct S\n  o: Option[Bool]\nend\n#{main_of("S.new(o: None)\n0")}"
    check(field)
  end

  def test_none_takes_type_from_assignment_to_an_existing_local
    check(main_of("y: Option[Int] = Some(1)\ny = None\n0"))
  end

  def test_t026_none_without_expected_type
    text = main_of("x = None\n0")
    diag = error_of(text)
    assert_equal "LUMA-T026", diag.code
    assert_equal "None", span_text(text, diag)
  end

  def test_t026_ok_without_error_type_and_err_without_ok_type
    assert_equal "LUMA-T026", error_of(main_of("x = Ok(1)\n0")).code
    assert_equal "LUMA-T026", error_of(main_of("x = Err(\"e\")\n0")).code
  end

  def test_t026_none_inside_some_without_context
    assert_equal "LUMA-T026", error_of(main_of("x = Some(None)\n0")).code
  end

  def test_t026_none_as_case_subject
    assert_equal "LUMA-T026", error_of(main_of("case None\nin Some(v)\n  v\nin None\n  0\nend")).code
  end

  # --- 型の不一致 ---

  def test_t001_wrong_payload_type
    text = main_of("x: Option[Int] = Some(\"a\")\n0")
    diag = error_of(text)
    assert_equal "LUMA-T001", diag.code
  end

  def test_t001_option_is_not_result
    assert_equal "LUMA-T001", error_of(main_of("x: Result[Int, String] = Some(1)\n0")).code
    assert_equal "LUMA-T001", error_of(main_of("x: Option[Int] = Some(1)\nx = Some(true)\n0")).code
  end

  def test_t001_different_instances_are_different_types
    text = "def f(o: Option[Int]): Int\n  0\nend\n#{main_of('f(Some(true))')}"
    assert_equal "LUMA-T001", error_of(text).code
  end

  # --- 型引数の個数(T024) ---

  def test_t024_wrong_number_of_type_arguments
    assert_equal "LUMA-T024", error_of(main_of("x: Option[Int, Int] = None\n0")).code
    assert_equal "LUMA-T024", error_of(main_of("x: Result[Int] = None\n0")).code
    assert_equal "LUMA-T024", error_of(main_of("x: Option = None\n0")).code
    assert_equal "LUMA-T024", error_of(main_of("x: Int[Int] = 1\n0")).code
  end

  # --- case/in と網羅性(準備として prelude の列挙型にも適用される) ---

  def test_t016_missing_none
    text = main_of("o: Option[Int] = Some(1)\ncase o\nin Some(v)\n  v\nend")
    diag = error_of(text)
    assert_equal "LUMA-T016", diag.code
    assert_includes diag.message, "None"
  end

  def test_t018_result_constructor_on_option
    text = main_of("o: Option[Int] = Some(1)\ncase o\nin Ok(v)\n  v\nelse\n  0\nend")
    assert_equal "LUMA-T018", error_of(text).code
  end

  def test_pattern_binding_has_the_payload_type
    assert_equal :Int, type_of_main("o: Option[Int] = Some(1)\ncase o\nin Some(v)\n  v\nin None\n  0\nend")
    text = main_of("o: Option[Int] = Some(1)\ncase o\nin Some(v)\n  v && true\nin None\n  0\nend")
    assert_equal "LUMA-T001", error_of(text).code
  end
end
