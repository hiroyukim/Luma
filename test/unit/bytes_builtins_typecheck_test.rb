# frozen_string_literal: true

require "minitest/autorun" unless defined?(Minitest::Test)
require "bytes_builtins_helpers"

# Issue #53 受け入れ条件: 型検査。根拠: ADR 0057 決定1の型の欄、ADR 0062、設計書3.4(Bytes への ==/!= は T001)。
class BytesBuiltinsTypecheckTest < Minitest::Test
  include BytesBuiltinsHelpers

  A = 'to_bytes("a")'

  def test_signatures
    assert_equal :Int, type_of("bytes_get(#{A}, 0)")
    assert_equal :Bytes, type_of("bytes_slice(#{A}, 0, 1)")
    assert_equal :Bytes, type_of("bytes_concat(#{A}, #{A})")
    assert_equal :Bytes, type_of("bytes_from_array([1, 2])")
    assert_equal :"Option[String]", type_of("string_from_utf8(#{A})")
  end

  def test_argument_types_are_checked_with_t001
    ["bytes_get(\"abc\", 0)", "bytes_get(#{A}, true)", "bytes_slice(#{A}, 0, \"1\")", "bytes_concat(#{A}, \"b\")",
     "bytes_from_array([true])", "bytes_from_array([\"a\"])", "string_from_utf8(\"a\")"].each do |call|
      assert_equal "LUMA-T001", code_of_source(call), call
    end
  end

  def test_argument_counts_are_checked_with_t009
    ["bytes_get(#{A})", "bytes_slice(#{A}, 0)", "bytes_concat(#{A})", "bytes_from_array([1], [2])",
     "string_from_utf8()"].each do |call|
      assert_equal "LUMA-T009", code_of_source(call), call
    end
  end

  def test_the_option_result_is_not_a_string
    assert_equal "LUMA-T001", code_of_source("s: String = string_from_utf8(#{A})\n0")
  end

  # 仕様(受け入れ条件): Bytes への ==/!= は従来どおり T001。
  def test_bytes_equality_is_still_t001
    assert_equal "LUMA-T001", code_of_source("#{A} == #{A}")
    assert_equal "LUMA-T001", code_of_source("bytes_concat(#{A}, #{A}) != #{A}")
  end

  def test_the_names_cannot_be_redefined_by_a_program
    assert_equal "LUMA-T005", error_of("def bytes_get(b: Bytes): Int\n  0\nend\ndef main: Int\n  0\nend\n").code
  end

  def test_diagnostic_span_of_an_arity_error_is_the_call
    text = main_of("bytes_slice(#{A}, 0)")
    assert_equal "bytes_slice(#{A}, 0)", text_at(text, error_of(text))
  end
end
