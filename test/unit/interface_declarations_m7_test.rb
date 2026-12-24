# frozen_string_literal: true

require "minitest/autorun" unless defined?(Minitest::Test)
require "interface_programs"

# Issue #22 の受け入れ条件「個別仕様確定後の型検査」(宣言と実装の検査: T005・T060〜T062・T067・T068)。
# 根拠: ADR 0016 第3節(明示的実装のみ・構造的一致では満たさない・型とインターフェースの組ごとに1つ・解決は静的)、
# ADR 0026 第2〜3節(診断 T060〜T068)、compiler_blueprint 3.6節。
class InterfaceDeclarationsM7Test < Minitest::Test
  include InterfacePrograms

  def test_t060_undefined_interface
    text = "struct S\n  x: Int\nend\nimpl Nope for S\nend\n#{main_of('0')}"
    assert_diag("LUMA-T060", text, "Nope")
  end

  def test_t060_a_struct_is_not_an_interface
    text = "struct S\n  x: Int\nend\nimpl S for S\nend\n#{main_of('0')}"
    assert_diag("LUMA-T060", text, "S")
  end

  def test_t061_impl_target_must_be_a_user_struct_or_enum
    ["Int", "String", "Array[Int]", "Option[Int]", "Result[Int, String]"].each do |target|
      text = "interface I\nend\nimpl I for #{target}\nend\n#{main_of('0')}"
      assert_diag("LUMA-T061", text, target)
    end
  end

  def test_t002_undefined_impl_type
    assert_diag("LUMA-T002", "interface I\nend\nimpl I for Ghost\nend\n#{main_of('0')}", "Ghost")
  end

  def test_t062_second_impl_for_the_same_type_and_interface
    second = "impl Shape for Rect\n  def area: Int\n    1\n  end\n  def scale(k: Int): Int\n    2\n  end\nend\n"
    text = "#{SHAPE}#{RECT}#{second}#{main_of('0')}"
    assert_diag("LUMA-T062", text, second.chomp)
  end

  def test_t068_generic_method_in_an_impl
    method = "def a[T](x: T): Int\n    1\n  end"
    text = "#{ONE_METHOD}impl I for S\n  #{method}\nend\n#{main_of('0')}"
    assert_diag("LUMA-T068", text, method)
  end

  def test_t005_duplicate_method_in_an_impl
    dup = "  def a: Int\n    2\n  end\n"
    text = "#{ONE_METHOD}impl I for S\n  def a: Int\n    1\n  end\n#{dup}end\n#{main_of('0')}"
    assert_diag("LUMA-T005", text, dup.strip)
  end

  def test_t005_duplicate_method_in_an_interface
    text = "interface I\n  def a: Int\n  def a: Int\nend\n#{main_of('0')}"
    diag = error_of(text)
    assert_equal "LUMA-T005", diag.code
    assert_equal text.rindex("def a: Int"), diag.primary_span.start_byte
  end

  def test_t005_duplicate_interface_and_clash_with_a_type
    assert_equal "LUMA-T005", error_of("interface I\nend\ninterface I\nend\n#{main_of('0')}").code
    assert_equal "LUMA-T005", error_of("struct I\n  x: Int\nend\ninterface I\nend\n#{main_of('0')}").code
    assert_equal "LUMA-T005", error_of("interface Int\nend\n#{main_of('0')}").code
    assert_equal "LUMA-T005", error_of("interface Option\nend\n#{main_of('0')}").code
  end

  def test_t067_interface_name_used_as_a_type
    assert_diag("LUMA-T067", "#{SHAPE}def f(x: Shape): Int\n  1\nend\n#{main_of('0')}", "Shape")
    assert_diag("LUMA-T067", "#{SHAPE}struct W\n  s: Shape\nend\n#{main_of('0')}", "Shape")
    assert_diag("LUMA-T067", "#{SHAPE}#{main_of("x: Shape = 1\n0")}", "Shape")
  end

  def test_explicit_self_parameter_is_rejected
    text = "#{ONE_METHOD}impl I for S\n  def a(self: S): Int\n    1\n  end\nend\n#{main_of('0')}"
    assert_equal "LUMA-T005", error_of(text).code
  end

  def test_t005_interface_and_module_share_a_name
    assert_equal "LUMA-T005", error_of("interface M\nend\nmodule M\nend\n#{main_of('0')}").code
  end
end
