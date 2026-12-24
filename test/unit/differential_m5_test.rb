# frozen_string_literal: true

# rubocop:disable Lint/InterpolationCheck -- 対象言語のソースを単引用符のRuby文字列で書くため

require "minitest/autorun" unless defined?(Minitest::Test)
require "m4_helpers"

# Issue #14 受け入れ条件5: 文字列の値・trapが参照評価器とVMで一致する。
# 根拠: compiler_blueprint 13節(差分検証)、3.4、3.6、ADR 0012。
class DifferentialM5Test < Minitest::Test
  include M4Helpers

  PROGRAMS = {
    "literal" => ['"hi"', "hi"],
    "escapes" => ['"a\\nb\\t\\r\\"\\\\\\#{x}"', "a\nb\t\r\"\\\#{x}"],
    "interpolation order and display" => ['"#{1}-#{true}-#{()}-#{"s"}-#{2 * 3}"', "1-true-()-s-6"],
    "multibyte bytesize" => ['bytesize("日本語😀")', 13],
    "multibyte scalar count" => ['scalar_count("日本語😀")', 4],
    "combining mark" => ["scalar_count(\"e\u0301\") * 10 + bytesize(\"e\u0301\")", 23],
    "to bytes length" => ['byte_length(to_bytes("héllo"))', 6],
    "nested interpolation" => ['"x#{"y#{1 + 1}z"}w"', "xy2zw"],
    "locals and calls" => [<<~'LUMA', 6],
      def greet(name: String): String
        "hello #{name}"
      end
      def main: Int
        msg = greet("世界")
        n = 0
        while n < 3
          msg = "#{msg}!"
          n = n + 1
        end
        bytesize(msg) - scalar_count(msg) + 2
      end
    LUMA
    "string from if" => [<<~'LUMA', 4],
      def main: Int
        s = if 1 < 2
          "ab#{1}"
        else
          "x"
        end
        bytesize(s) + 1
      end
    LUMA
    "string value of unit function" => [<<~'LUMA', 2],
      def noop: Unit
        ()
      end
      def main: Int
        bytesize("#{noop()}")
      end
    LUMA
    "short circuit with interpolation" => ['if false && (bytesize("#{1 / 0}") == 0)
      1
    else
      2
    end', 2]
  }.freeze

  TRAPS = {
    "first division by zero wins (left to right)" => '"#{1 / 0}#{2 / 0}"',
    "trap inside nested interpolation" => '"a#{"b#{5 % 0}"}"',
    "trap in argument of builtin" => 'bytesize("#{1 / 0}")'
  }.freeze

  def both(text)
    ast = parse(text)
    typed = Luma::TypeChecker.new.check(ast)
    [Luma::Evaluator.new.evaluate(ast), Luma::VM.new.run(Luma::Compiler.new.compile(typed))]
  end

  PROGRAMS.each do |name, (text, expected)|
    define_method("test_value_agrees_#{name.tr(' ', '_')}") do
      ref, vm = both(text)
      refute ref.trapped?, name
      assert_equal expected, ref.value
      assert_equal expected, vm.value
      assert_equal ref.value.encoding, vm.value.encoding if ref.value.is_a?(String)
    end
  end

  TRAPS.each do |name, text|
    define_method("test_trap_agrees_#{name.tr(' ', '_')}") do
      ref, vm = both(text)
      assert ref.trapped?, name
      assert_equal ref.trap, vm.trap
    end
  end

  def test_left_to_right_trap_span_is_first_division
    ref, vm = both('"#{1 / 0}#{2 / 0}"')
    assert_equal [3, 8], [ref.trap.primary_span.start_byte, ref.trap.primary_span.end_byte]
    assert_equal ref.trap.primary_span, vm.trap.primary_span
  end

  def test_bytes_value_agrees
    ref, vm = both('to_bytes("あ")')
    assert_equal ref.value, vm.value
    assert_equal Encoding::BINARY, ref.value.encoding
    assert_equal Encoding::BINARY, vm.value.encoding
  end
end

# rubocop:enable Lint/InterpolationCheck
