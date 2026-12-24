# frozen_string_literal: true

require "minitest/autorun" unless defined?(Minitest::Test)
require "enum_helpers"
require "enum_programs"

# Issue #16 受け入れ条件: 参照評価器とVM(通常・GC stress)の値とtrapが一致する。
# 根拠: compiler_blueprint 13節(差分検証)、3.4、3.6(評価順)、ADR 0016・0018。
class EnumDifferentialM6Test < Minitest::Test
  include EnumHelpers
  include EnumPrograms

  def self.slug(name) = name.tr(" ", "_").tr("-", "_")

  PROGRAMS.each do |name, (text, expected)|
    define_method("test_value_agrees_#{slug(name)}") do
      ref, vm = both(text)
      refute ref.trapped?, name
      assert_equal expected, ref.value
      assert_equal expected, vm.value
      stressed = Luma::VM.new(heap: Luma::Heap.new(stress: true)).run(compile(text))
      assert_equal expected, stressed.value, "GC stress changed the result"
    end
  end

  TRAPS.each do |name, text|
    define_method("test_trap_agrees_#{slug(name)}") do
      ref, vm = both(text)
      assert ref.trapped?, name
      assert vm.trapped?
      assert_equal ref.trap, vm.trap
    end
  end

  def test_trap_span_is_first_in_source_order
    text = TRAPS["first trap wins in payload order"]
    ref, vm = both(text)
    assert_equal text.index("1 % 0"), ref.trap.primary_span.start_byte
    assert_equal ref.trap.primary_span, vm.trap.primary_span
  end

  # 表示形式(traceとCLIが使う)。型名と同じ名前の値は等しい。
  def test_enum_value_display_and_equality
    assert_equal "Rect(2, 3)", Luma::EnumValue.new("Shape", "Rect", [2, 3]).to_s
    assert_equal "Empty", Luma::EnumValue.new("Shape", "Empty", []).to_s
    assert_equal "Text(\"a\")", Luma::EnumValue.new("Msg", "Text", ["a"]).to_s
    assert_equal Luma::EnumValue.new("Shape", "Empty", []), Luma::EnumValue.new("Shape", "Empty", [])
    refute_equal Luma::EnumValue.new("Shape", "Empty", []), Luma::EnumValue.new("Other", "Empty", [])
  end

  def test_gc_keeps_enum_payload_chains_alive
    count = 40
    nodes = (1..count).reduce("Nil") { |acc, n| "Cons(#{n}, #{acc})" }
    text = "#{LIST}def main: Int\n  sum(#{nodes})\nend\n"
    heap = Luma::Heap.new(stress: true)
    result = Luma::VM.new(heap: heap).run(compile(text))
    assert_equal count * (count + 1) / 2, result.value
    assert_operator heap.stats.cycles.length, :>, 0
  end
end
