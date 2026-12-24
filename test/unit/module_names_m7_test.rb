# frozen_string_literal: true

require "minitest/autorun" unless defined?(Minitest::Test)
require "module_programs"

# Issue #19: モジュール・関数名の宣言の衝突(T005)と、モジュールの関数が入口になれないこと(T012)。
# 根拠: compiler_blueprint 3.6節、ADR 0023 第2節(名前空間は1段、型・コンストラクタと名前を共有しない)・第3節。
class ModuleNamesM7Test < Minitest::Test
  include ModulePrograms

  # --- 重複の診断(T005) ---

  def test_t005_duplicate_module
    text = "module M\n  def f: Int\n    1\n  end\nend\nmodule M\nend\n#{main_of('0')}"
    diag = error_of(text)
    assert_equal "LUMA-T005", diag.code
    assert_equal "module M\nend", span_text(text, diag)
  end

  def test_t005_duplicate_function_in_a_module
    text = "module M\n  def f: Int\n    1\n  end\n  def f: Int\n    2\n  end\nend\n#{main_of('0')}"
    assert_equal "LUMA-T005", error_of(text).code
  end

  def test_t005_module_name_clashes_with_a_type
    ["struct M\n  x: Int\nend\n", "enum M\n  A\nend\n"].each do |type_def|
      assert_equal "LUMA-T005", error_of("#{type_def}module M\nend\n#{main_of('0')}").code, type_def
    end
    assert_equal "LUMA-T005", error_of("module Int\nend\n#{main_of('0')}").code
  end

  def test_t005_module_function_named_like_a_constructor
    text = "enum E\n  Red\nend\nmodule M\n  def Red: Int\n    1\n  end\nend\n#{main_of('0')}"
    assert_equal "LUMA-T005", error_of(text).code
    assert_equal "LUMA-T005", error_of("module M\n  def Some: Int\n    1\n  end\nend\n#{main_of('0')}").code
  end

  def test_main_inside_a_module_is_not_the_entry
    text = "module M\n  def main: Int\n    1\n  end\nend\n"
    error = assert_raises(Luma::CompileError) { Luma::Entry.find_main(parse(text)) }
    assert_equal "LUMA-T012", error.diagnostic.code
  end
end
