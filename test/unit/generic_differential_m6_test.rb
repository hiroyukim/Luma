# frozen_string_literal: true

require "minitest/autorun" unless defined?(Minitest::Test)
require "generic_programs"

# Issue #16(Option/Result・最小のジェネリクス・try)の受け入れ条件: 参照評価器とVM(通常・GC stress)の値が一致する。
# 根拠: compiler_blueprint 3.4(Option/Result)、3.6(try の脱糖)、13節(差分検証)、ADR 0016・0019。
class GenericDifferentialM6Test < Minitest::Test
  include GenericPrograms

  def self.slug(name) = name.tr(" ", "_").tr("-", "_")

  PROGRAMS.each do |name, (text, expected)|
    define_method("test_value_agrees_#{slug(name)}") do
      ref, vm = both(text)
      refute ref.trapped?, name
      refute vm.trapped?, name
      assert_equal expected, ref.value
      assert_equal expected, vm.value
      stressed = Luma::VM.new(heap: Luma::Heap.new(stress: true)).run(compile(text))
      assert_equal expected, stressed.value, "GC stress changed the result"
    end
  end

  # 3.4: Option/Result は列挙型。実行結果の表示は通常の列挙型と同じ。
  def test_option_value_displays_like_an_enum
    ref, vm = both("Some(7)")
    assert_equal "Some(7)", ref.value.to_s
    assert_equal ref.value, vm.value
    assert_equal "Option", vm.value.type_name
  end

  SUGAR = <<~LUMA
    def f(n: Int): Result[Int, String]
      x = try(positive(n))
      Ok(x + 1)
    end
  LUMA

  DESUGARED = <<~LUMA
    def f(n: Int): Result[Int, String]
      x = case positive(n)
          in Ok(v)
            v
          in Err(e)
            return Err(e)
          end
      Ok(x + 1)
    end
  LUMA

  # 3.6: try は case と return への脱糖。脱糖した関数と値が一致する。
  def test_try_is_equivalent_to_its_desugaring
    { 1 => 2, 0 => -12 }.each do |n, expected|
      [SUGAR, DESUGARED].each do |body|
        ref, vm = both("#{TRY_FNS}#{body}#{main_of("value(f(#{n}))")}")
        assert_equal expected, ref.value
        assert_equal expected, vm.value
      end
    end
  end
end
