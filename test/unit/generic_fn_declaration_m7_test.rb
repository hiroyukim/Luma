# frozen_string_literal: true

require "minitest/autorun" unless defined?(Minitest::Test)
require "generic_fn_programs"

# Issue #21・#16: ジェネリックな関数の宣言の検査(T005・T023・T012・T002)と、型パラメータが無制約であること。
# 根拠: ADR 0006 第3節(無制約)、ADR 0016 第3節(T023)、ADR 0022。
class GenericFnDeclarationM7Test < Minitest::Test
  include GenericFnPrograms

  def main_type(text) = check(text).children.find { |c| c.node.name == "main" }.type

  def instance_names(text) = check(text).children.map { |c| c.node.name }

  # --- 宣言の検査(T005・T023・T012) ---

  def test_t023_more_than_four_type_parameters
    text = "def big[A, B, C, D, E](a: A): A\n  a\nend\n#{main_of('0')}"
    diag = error_of(text)
    assert_equal "LUMA-T023", diag.code
    assert_equal "def big[A, B, C, D, E](a: A): A\n  a\nend", span_text(text, diag)
  end

  def test_four_type_parameters_are_allowed
    check("def four[A, B, C, D](a: A): A\n  a\nend\n#{main_of('four[Int, Int, Int, Int](1)')}")
  end

  def test_t005_duplicate_type_parameter
    assert_equal "LUMA-T005", error_of("def f[T, T](x: T): T\n  x\nend\n#{main_of('0')}").code
  end

  def test_t005_type_parameter_named_like_a_builtin_or_declared_type
    assert_equal "LUMA-T005", error_of("def f[Int](x: Int): Int\n  x\nend\n#{main_of('0')}").code
    assert_equal "LUMA-T005", error_of("struct T\n  v: Int\nend\ndef f[T](x: T): T\n  x\nend\n#{main_of('0')}").code
  end

  def test_t005_generic_name_collides_with_another_function
    assert_equal "LUMA-T005", error_of("#{ID}def id(x: Int): Int\n  x\nend\n#{main_of('0')}").code
  end

  def test_t012_main_cannot_be_generic
    error = assert_raises(Luma::CompileError) { Luma::Entry.find_main(parse("def main[T]: Int\n  0\nend\n")) }
    assert_equal "LUMA-T012", error.diagnostic.code
  end

  def test_t002_undefined_type_in_an_unused_generic_signature
    assert_equal "LUMA-T002", error_of("def f[T](x: Nope): T\n  x\nend\n#{main_of('0')}").code
  end

  def test_t002_type_parameter_is_not_visible_outside_its_function
    text = "#{ID}def g(x: T): Int\n  0\nend\n#{main_of('0')}"
    assert_equal "LUMA-T002", error_of(text).code
  end

  # --- 型パラメータの上でできる操作は受け渡しだけ(ADR 0006 3: 無制約) ---

  # 特殊化後のIntでは通ってしまう演算も、宣言の検査(不透明な型)で拒否する(ADR 0022)。使われていなくても拒否する。
  def test_t001_arithmetic_on_a_type_parameter_is_rejected
    text = "def inc[T](x: T): T\n  x + 1\nend\n#{main_of('inc[Int](1)')}"
    diag = error_of(text)
    assert_equal "LUMA-T001", diag.code
    assert_equal "x", span_text(text, diag)
    assert_equal "LUMA-T001", error_of("def inc[T](x: T): T\n  x + 1\nend\n#{main_of('0')}").code
  end

  def test_t001_equality_and_interpolation_on_a_type_parameter_are_rejected
    assert_equal "LUMA-T001", error_of("def eq[T](x: T): Bool\n  x == x\nend\n#{main_of('0')}").code
    assert_equal "LUMA-T001", error_of("def show[T](x: T): String\n  \"\#{x}\"\nend\n#{main_of('0')}").code
  end
end
