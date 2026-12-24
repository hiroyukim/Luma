# frozen_string_literal: true

require "minitest/autorun" unless defined?(Minitest::Test)
require "interface_programs"

# Issue #22 の受け入れ条件「個別仕様確定後の型検査」(メソッド呼出しの静的な解決: T001・T002・T009・T044・T066)。
# 根拠: ADR 0016 第3節(解決は静的)、ADR 0026 第3節。
class InterfaceCallsM7Test < Minitest::Test
  include InterfacePrograms

  def test_method_without_interface_on_a_type_with_other_impls_is_t002
    text = "#{SHAPE}#{RECT}#{main_of('Rect.new(w: 1, h: 1).nope()')}"
    assert_diag("LUMA-T002", text, "Rect.new(w: 1, h: 1).nope()")
  end

  def test_t066_ambiguous_method_name_across_interfaces
    text = "interface A\n  def go: Int\nend\ninterface B\n  def go: Int\nend\nstruct S\n  v: Int\nend\n" \
           "impl A for S\n  def go: Int\n    1\n  end\nend\nimpl B for S\n  def go: Int\n    2\n  end\nend\n"
    assert_diag("LUMA-T066", "#{text}#{main_of('S.new(v: 1).go()')}", "S.new(v: 1).go()")
    assert_equal 0, both("#{text}#{main_of('0')}").first.value # 呼ばなければ曖昧ではない
  end

  def test_t009_wrong_argument_count_and_t001_wrong_argument_type
    base = "#{SHAPE}#{RECT}"
    assert_diag("LUMA-T009", "#{base}#{main_of('Rect.new(w: 1, h: 1).scale()')}", "Rect.new(w: 1, h: 1).scale()")
    assert_equal "LUMA-T009", error_of("#{base}#{main_of('Rect.new(w: 1, h: 1).area(1)')}").code
    diag = error_of("#{base}#{main_of('Rect.new(w: 1, h: 1).scale(true)')}")
    assert_equal "LUMA-T001", diag.code
    assert_equal "true", span_text("#{base}#{main_of('Rect.new(w: 1, h: 1).scale(true)')}", diag)
  end

  def test_t044_method_does_not_take_a_block
    text = "#{SHAPE}#{RECT}#{main_of('Rect.new(w: 1, h: 1).area() do |x| x end')}"
    assert_equal "LUMA-T044", error_of(text).code
  end

  def test_t001_method_call_on_a_type_without_methods
    assert_equal "LUMA-T001", error_of(main_of("x = 5\nx.area()")).code
  end

  def test_self_is_not_available_outside_an_impl_method
    assert_diag("LUMA-T002", main_of("self"), "self")
  end

  def test_array_methods_are_unchanged
    assert_equal 3, both(main_of("xs: Array[Int] = []\nxs.push(3)\nxs[0]")).last.value
  end
end
