# frozen_string_literal: true

require "minitest/autorun" unless defined?(Minitest::Test)
require "struct_helpers"

# Issue #14(構造体)受け入れ条件: 宣言の検査とエントリ。根拠: compiler_blueprint 3.4(公称型)、3.3(main)、ADR 0013。
class StructDeclarationM5Test < Minitest::Test
  include StructHelpers

  def check(text) = Luma::TypeChecker.new.check(parse(text))

  def span_text(text, diag) = text.byteslice(diag.primary_span.start_byte, diag.primary_span.length)

  def entry_error(text)
    Luma::Entry.find_main(parse(text))
    flunk "expected a CompileError"
  rescue Luma::CompileError => e
    e.diagnostic
  end

  def test_declaration_errors
    assert_equal "LUMA-T005", error_of("struct A\nend\nstruct A\nend\ndef main: Int\n  0\nend\n").code
    assert_equal "LUMA-T005", error_of("struct Int\nend\ndef main: Int\n  0\nend\n").code
    assert_equal "LUMA-T005", error_of("struct Never\nend\ndef main: Int\n  0\nend\n").code
    dup = "struct A\n  x: Int\n  x: Bool\nend\ndef main: Int\n  0\nend\n"
    assert_equal ["LUMA-T013", "x: Bool"], [error_of(dup).code, span_text(dup, error_of(dup))]
    reserved = "struct A\n  new: Int\nend\ndef main: Int\n  0\nend\n"
    assert_equal "LUMA-T013", error_of(reserved).code
  end

  def test_main_cannot_return_struct
    text = "#{USER}def main: User\n  User.new(name: \"A\", age: 1)\nend\n"
    assert_equal "LUMA-T012", entry_error(text).code
  end

  def test_struct_named_main_is_not_the_entry_point
    text = "struct main\nend\ndef main: Int\n  1\nend\n"
    assert_instance_of Luma::AST::Def, Luma::Entry.find_main(parse(text))
    assert_equal :Unit, check(text).type
  end

  def test_only_structs_has_no_main
    assert_equal "LUMA-T012", entry_error("struct A\nend\n").code
  end
end
