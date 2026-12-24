# frozen_string_literal: true

require "minitest/autorun" unless defined?(Minitest::Test)
require "generic_programs"

# Issue #16(最小のジェネリクス単相化)の受け入れ条件: 宣言の検査と上限(T022・T023)、prelude名の保護。
# 根拠: compiler_blueprint 235行(単相化の上限と診断)、ADR 0016 第3節、ADR 0019。
class GenericDeclarationM6Test < Minitest::Test
  include GenericPrograms

  # --- 名前の衝突 ---

  def test_t005_user_cannot_redefine_prelude_names
    assert_equal "LUMA-T005", error_of("enum Option\n  A\nend\n#{main_of('0')}").code
    assert_equal "LUMA-T005", error_of("enum E\n  Some(Int)\nend\n#{main_of('0')}").code
    assert_equal "LUMA-T005", error_of("def None: Int\n  0\nend\n#{main_of('0')}").code
  end

  # --- 利用者のジェネリックな列挙型と上限(ADR 0016: T022・T023) ---

  def test_generic_enum_declared_and_instantiated_by_use
    check("#{GENERIC_ENUMS}#{main_of('total(Cons(1, Nil))')}")
  end

  def test_t023_more_than_four_type_parameters
    text = "enum Big[A, B, C, D, E]\n  X(A)\nend\n#{main_of('0')}"
    diag = error_of(text)
    assert_equal "LUMA-T023", diag.code
    assert_equal "enum Big[A, B, C, D, E]\n  X(A)\nend", span_text(text, diag)
  end

  def test_four_type_parameters_are_allowed
    check("enum Four[A, B, C, D]\n  X(A, B, C, D)\nend\n#{main_of('0')}")
  end

  def test_t005_duplicate_type_parameter
    assert_equal "LUMA-T005", error_of("enum E[T, T]\n  X(T)\nend\n#{main_of('0')}").code
  end

  def test_t002_undefined_type_in_an_unused_generic_enum
    assert_equal "LUMA-T002", error_of("enum E[T]\n  X(Nope)\nend\n#{main_of('0')}").code
  end

  def test_t022_polymorphic_recursion_is_rejected
    text = "enum Nest[T]\n  Leaf(T)\n  Wrap(Nest[Array[T]])\nend\n#{main_of('0')}"
    diag = error_of(text)
    assert_equal "LUMA-T022", diag.code
    assert_equal "Nest[Array[T]]", span_text(text, diag)
  end

  def test_t022_instantiation_limit_for_mutual_growth
    text = "enum A[T]\n  X(B[Array[T]])\n  N\nend\nenum B[T]\n  Y(A[T])\n  M\nend\n" \
           "def f(a: A[Int]): Int\n  0\nend\n#{main_of('0')}"
    diag = error_of(text)
    assert_equal "LUMA-T022", diag.code
    assert_includes diag.message, "limit"
  end

  def test_instance_table_lists_only_used_instances
    typed = check("#{OPTION_FNS}#{main_of('get(pick(true))')}")
    assert_equal ["Option[Int]"], typed.enums.map(&:first)
  end

  # --- 型パラメータの構文 ---

  def test_lowercase_type_parameter_is_a_parse_error
    assert_equal "LUMA-P005", parse_error_of("enum Box[t]\n  X(t)\nend\n#{main_of('0')}").code
  end

  def test_empty_type_parameter_list_is_a_parse_error
    assert_equal "LUMA-P005", parse_error_of("enum Box[]\n  X\nend\n#{main_of('0')}").code
  end
end
