# frozen_string_literal: true

require "minitest/autorun" unless defined?(Minitest::Test)
require "enum_helpers"

# Issue #16 受け入れ条件: 非網羅・重複・不一致の診断(codeとSpan)、文としての case。
# 根拠: compiler_blueprint 3.4(網羅性とワイルドカードの規則)、ADR 0016 第2節(T016〜T018)、ADR 0018。
class EnumCaseDiagnosticsM6Test < Minitest::Test
  include EnumHelpers

  # --- T016 非網羅 ---

  def test_t016_lists_missing_constructors_at_the_case
    text = prog(arm("Circle(r)", "r"))
    diag = error_of(text)
    assert_equal "LUMA-T016", diag.code
    assert_includes diag.message, "Rect"
    assert_includes diag.message, "Empty"
    refute_includes diag.message, "Circle"
    assert_equal text.index("case s"), diag.primary_span.start_byte
    assert_equal "case s\n  in Circle(r)\n    r\n  end", span_text(text, diag)
  end

  def test_t016_for_case_without_arms
    assert_equal "LUMA-T016", error_of(prog("")).code
  end

  # --- T017 重複した腕 ---

  def test_t017_duplicate_arm_points_at_the_pattern
    text = prog([arm("Circle(r)", "r"), arm("Circle(q)", "q"), arm("Rect(w, h)"), arm("Empty")].join)
    diag = error_of(text)
    assert_equal "LUMA-T017", diag.code
    assert_equal "Circle(q)", span_text(text, diag)
  end

  # --- T018 パターンの不一致 ---

  def test_t018_unknown_constructor
    text = prog(arm("Triangle(x)"))
    diag = error_of(text)
    assert_equal ["LUMA-T018", "Triangle(x)"], [diag.code, span_text(text, diag)]
  end

  def test_t018_constructor_of_another_enum
    text = "enum Other\n  Zed\nend\n#{prog(arm('Zed'))}"
    assert_equal "LUMA-T018", error_of(text).code
  end

  def test_t018_wrong_binding_count
    assert_equal "LUMA-T018", error_of(prog(arm("Rect(w)"))).code
    assert_equal "LUMA-T018", error_of(prog(arm("Empty(x)"))).code
    assert_equal "LUMA-T018", error_of(prog(arm("Circle"))).code
  end

  def test_t018_subject_is_not_an_enum
    text = "#{SHAPE}def f(n: Int): Int\n  case n\n  in Empty\n    0\n  else\n    1\n  end\nend\n#{main_of('0')}"
    diag = error_of(text)
    assert_equal %w[LUMA-T018 n], [diag.code, span_text(text, diag)]
  end

  # --- 腕の型と文としての case(ADR 0016: 全腕の型が一致、文なら全腕が Unit) ---

  def test_t008_arm_types_must_match
    text = prog([arm("Circle(r)", "r"), arm("Rect(w, h)", "true"), arm("Empty")].join)
    assert_equal "LUMA-T008", error_of(text).code
  end

  def test_t008_case_used_as_statement_needs_unit_arms
    text = "#{SHAPE}def f(s: Shape): Int\n  case s\n  in Empty\n    1\n  else\n    2\n  end\n  3\nend\n" \
           "#{main_of('0')}"
    assert_equal "LUMA-T008", error_of(text).code
    ok = "#{SHAPE}def f(s: Shape): Int\n  v = 0\n  case s\n  in Empty\n    v = 1\n  else\n    v = 2\n  end\n  v\n" \
         "end\n#{main_of('0')}"
    assert_equal :Unit, check(ok).type
  end

  # --- バインドのスコープ ---

  def test_binding_is_not_visible_after_the_arm
    text = "#{SHAPE}def f(s: Shape): Int\n  case s\n  in Circle(r)\n    r\n  else\n    0\n  end\n  r\nend\n" \
           "#{main_of('0')}"
    diag = error_of(text)
    assert_equal %w[LUMA-T002 r], [diag.code, span_text(text, diag)]
  end

  def test_binding_is_not_visible_in_other_arms
    text = prog([arm("Circle(r)", "r"), arm("Rect(w, h)", "r"), arm("Empty")].join)
    assert_equal "LUMA-T002", error_of(text).code
  end

  def test_same_binding_name_with_different_types_in_different_arms
    text = "enum Msg\n  Text(String)\n  Num(Int)\nend\ndef f(m: Msg): Int\n  case m\n  in Text(v)\n    " \
           "bytesize(v)\n  in Num(v)\n    v\n  end\nend\n#{main_of('0')}"
    assert_equal :Unit, check(text).type
  end

  def test_duplicate_binding_names_in_one_pattern_are_t005
    assert_equal "LUMA-T005", error_of(prog([arm("Rect(a, a)"), arm("Circle(_)"), arm("Empty")].join)).code
    assert_equal :Unit, check(prog([arm("Rect(_, _)"), arm("Circle(_)"), arm("Empty")].join)).type
  end

  def test_variable_assigned_in_only_some_arms_is_unassigned_after
    text = "#{SHAPE}def f(s: Shape): Int\n  case s\n  in Empty\n    x = 1\n  else\n    ()\n  end\n  x\nend\n" \
           "#{main_of('0')}"
    assert_equal "LUMA-T003", error_of(text).code
  end

  def test_shadowed_binding_restores_outer_variable_type
    text = "enum M\n  S(String)\nend\ndef f(m: M): Int\n  v = 5\n  case m\n  in S(v)\n    t = bytesize(v)\n  end\n  " \
           "v + 1\nend\n#{main_of('0')}"
    assert_equal :Unit, check(text).type
  end
end
