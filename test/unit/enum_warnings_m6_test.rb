# frozen_string_literal: true

require "minitest/autorun" unless defined?(Minitest::Test)
require "enum_helpers"

# Issue #16 受け入れ条件: 警告 LUMA-W001(束縛が外側のローカルを隠す)・W002(網羅済みの else)。
# 警告は検査を止めず、severity :warning でcodeとSpanを持つ。根拠: ADR 0016 第2節。
class EnumWarningsM6Test < Minitest::Test
  include EnumHelpers

  def test_w002_else_after_exhaustive_arms
    text = prog([arm("Circle(r)", "r"), arm("Rect(w, h)"), arm("Empty", "0"), "  else\n    9\n"].join)
    warnings = check_with_warnings(text)
    assert_equal ["LUMA-W002"], warnings.map(&:code)
    assert_equal :warning, warnings.first.severity
    assert_equal "else", span_text(text, warnings.first).split("\n").first
  end

  def test_no_w002_when_else_is_needed
    assert_empty check_with_warnings(prog("#{arm('Circle(r)', 'r')}  else\n    0\n"))
  end

  def test_w001_binding_hides_outer_local
    text = "#{SHAPE}def f(s: Shape): Int\n  r = 5\n  case s\n  in Circle(r)\n    r\n  else\n    r\n  end\nend\n" \
           "#{main_of('0')}"
    warnings = check_with_warnings(text)
    assert_equal ["LUMA-W001"], warnings.map(&:code)
    assert_equal "r", span_text(text, warnings.first)
    assert_equal text.index("Circle(r)") + 7, warnings.first.primary_span.start_byte
  end

  def test_w001_not_reported_for_wildcard_or_fresh_names
    assert_empty check_with_warnings(prog([arm("Circle(_)"), arm("Rect(a, b)"), arm("Empty")].join))
  end

  def test_programs_without_case_have_no_warnings
    assert_empty check_with_warnings(main_of("1 + 2"))
  end
end
