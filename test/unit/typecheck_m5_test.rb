# frozen_string_literal: true

# rubocop:disable Lint/InterpolationCheck -- 対象言語のソースを単引用符のRuby文字列で書くため

require "minitest/autorun" unless defined?(Minitest::Test)
require "m4_helpers"

# Issue #14 受け入れ条件1・4(型): String/Bytesの型、補間の表示変換、最小API。
# 根拠: compiler_blueprint 3.4(StringとBytesを分ける)、3.6、ADR 0012。
class TypecheckM5Test < Minitest::Test
  include M4Helpers

  def type_of(text) = Luma::TypeChecker.new.check(parse(text)).type

  def error_of(text)
    Luma::TypeChecker.new.check(parse(text))
    flunk "expected a CompileError"
  rescue Luma::CompileError => e
    e.diagnostic
  end

  def test_literal_is_string
    assert_equal :String, type_of('"a"')
  end

  def test_interpolation_is_string_for_int_bool_unit_string
    assert_equal :String, type_of('"#{1}#{true}#{()}#{"s"}"')
  end

  def test_interpolation_of_expression_with_locals
    assert_equal :Unit, type_of("def main: Int\n  x = 1\n  s = \"v=\#{x + 1}\"\n  bytesize(s)\nend\n")
  end

  def test_string_annotation_and_parameter
    assert_equal :Unit, type_of("def f(s: String): String\n  s\nend\ndef main: Int\n  bytesize(f(\"a\"))\nend\n")
  end

  # 3.4: StringとBytesを混同しない。
  def test_string_is_not_bytes_in_declaration
    diag = error_of("def main: Int\n  b: Bytes = \"a\"\n  0\nend\n")
    assert_equal "LUMA-T001", diag.code
  end

  def test_bytes_is_not_string_in_declaration
    diag = error_of("def main: Int\n  s: String = to_bytes(\"a\")\n  0\nend\n")
    assert_equal "LUMA-T001", diag.code
  end

  def test_bytes_is_not_string_as_argument
    assert_equal "LUMA-T001", error_of('bytesize(to_bytes("a"))').code
    assert_equal "LUMA-T001", error_of('byte_length("a")').code
  end

  def test_bytes_cannot_be_interpolated
    assert_equal "LUMA-T001", error_of('"#{to_bytes("a")}"').code
  end

  def test_reassigning_string_variable_to_bytes_is_t004
    text = "def main: Int\n  s = \"a\"\n  s = to_bytes(\"a\")\n  0\nend\n"
    assert_equal "LUMA-T004", error_of(text).code
  end

  def test_return_type_string_vs_bytes
    assert_equal "LUMA-T007", error_of("def f: Bytes\n  \"a\"\nend\ndef main: Int\n  0\nend\n").code
  end

  # 文字列にIntの演算・比較・条件は無い(未対応)。
  def test_no_string_arithmetic_equality_or_condition
    assert_equal "LUMA-T001", error_of('"a" + "b"').code
    assert_equal "LUMA-T001", error_of('-"a"').code
    assert_equal "LUMA-T001", error_of('"a" == "a"').code
    assert_equal "LUMA-T001", error_of('1 == "a"').code
    assert_equal "LUMA-T006", error_of("def main: Int\n  if \"a\"\n    1\n  else\n    2\n  end\nend\n").code
  end

  # 最小API(ADR 0012): bytesize/scalar_count: String -> Int、to_bytes: String -> Bytes、byte_length: Bytes -> Int
  def test_builtin_signatures
    assert_equal :Int, type_of('bytesize("a")')
    assert_equal :Int, type_of('scalar_count("a")')
    assert_equal :Bytes, type_of('to_bytes("a")')
    assert_equal :Int, type_of('byte_length(to_bytes("a"))')
  end

  def test_builtin_argument_type_and_arity
    diag = error_of("bytesize(1)")
    assert_equal ["LUMA-T001", 9, 10], [diag.code, diag.primary_span.start_byte, diag.primary_span.end_byte]
    assert_equal "LUMA-T009", error_of('bytesize("a", "b")').code
    assert_equal "LUMA-T009", error_of("bytesize()").code
  end

  def test_user_function_cannot_redefine_builtin
    diag = error_of("def bytesize(s: String): Int\n  0\nend\ndef main: Int\n  0\nend\n")
    assert_equal "LUMA-T005", diag.code
  end

  def test_unknown_type_name_is_still_t002
    assert_equal "LUMA-T002", error_of("def f(x: Str): Int\n  0\nend\ndef main: Int\n  0\nend\n").code
  end

  # 診断のSpanは補間内の式を指す。
  def test_error_span_points_into_interpolation
    diag = error_of('"a#{1 + true}"')
    assert_equal "LUMA-T001", diag.code
    assert_equal [8, 12], [diag.primary_span.start_byte, diag.primary_span.end_byte]
  end
end

# rubocop:enable Lint/InterpolationCheck
