# frozen_string_literal: true

require "minitest/autorun" unless defined?(Minitest::Test)
require "module_programs"

# Issue #25: `Std::IO` を1つの名前として扱う構文(ADR 0025 暫定判断)。
# 根拠: compiler_blueprint 3.6節(読込み・出力の行: 名前空間は `Std::IO`、`Std::IO.puts(value)`)。
class StdlibParserM7Test < Minitest::Test
  include ModulePrograms

  def call_of(text) = items("#{text}\n").first

  def test_module_name_may_be_double_colon_separated
    mod = items("module Std::IO\nend\n").first
    assert_equal "Std::IO", mod.name
    assert_equal "module Std::IO\nend".bytesize, mod.span.end_byte
  end

  def test_each_module_name_segment_must_be_uppercase
    assert_equal "LUMA-P005", parse_error_of("module Std::io\nend\n").code
  end

  def test_module_name_rejects_spaces_around_colons
    assert_equal "LUMA-P005", parse_error_of("module Std :: IO\nend\n").code
    assert_equal "LUMA-P005", parse_error_of("module Std::\nend\n").code
  end

  def test_dotted_call_on_a_namespaced_module
    call = call_of('Std::IO.puts("hi")')
    assert_instance_of Luma::AST::Call, call
    assert_equal "Std::IO.puts", call.name
    assert_equal 1, call.arguments.length
    assert_equal 'Std::IO.puts("hi")'.bytesize, call.span.end_byte
  end

  def test_double_colon_call_on_a_namespaced_module
    assert_equal "Std::IO::puts", call_of('Std::IO::puts("hi")').name
  end

  def test_existing_single_segment_qualified_call_is_unchanged
    assert_equal "App::f", call_of("App::f(1)").name
  end

  def test_dotted_call_requires_parentheses_and_no_spaces
    assert_equal "LUMA-P005", parse_error_of("Std::IO.puts\n").code
    assert_equal "LUMA-P005", parse_error_of("Std::IO .puts(1)\n").code
    assert_equal "LUMA-P005", parse_error_of("Std::IO. puts(1)\n").code
  end
end
