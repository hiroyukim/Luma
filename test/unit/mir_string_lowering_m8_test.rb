# frozen_string_literal: true

require "m8_helpers"

# Issue #31 受け入れ条件1・2(MIRのヒープ命令とlowering)。根拠: compiler_blueprint 6節(MIR)・7節(ObjRefと即値の区別)、
# ADR 0012(補間は左から右、String以外はTO_S)、ADR 0030 第2節(NewString/Concat/ToS/StrMeasure)。
class MIRStringLoweringM8Test < Minitest::Test
  include M8Helpers

  def instructions_of(text, klass) = all_instructions(mir_function(text)).grep(klass)

  def test_literal_becomes_new_string_with_a_ref_typed_dest_not_a_const
    program = mir("def main: Int\n  bytesize(\"héllo\")\nend\n")
    function = program.functions.first
    new_string = all_instructions(function).grep(Luma::MIR::NewString).first
    assert_equal "héllo", new_string.value
    assert program.types.heap_ref?(new_string.type)
    assert_empty(all_instructions(function).grep(Luma::MIR::Const).select { |c| c.value.is_a?(String) })
  end

  # 設計書3.6・ADR 0012: 部分を左から右に評価し、String以外はToS、最後にConcat n。
  def test_interpolation_evaluates_parts_left_to_right_then_concats
    function = mir_function("def main: Int\n  x = 7\n  bytesize(\"a\#{x}b\#{true}\")\nend\n")
    kinds = all_instructions(function).map { |i| i.class.name.split("::").last }
    tail = kinds.drop_while { |k| k != "NewString" }
    assert_equal %w[NewString LoadLocal ToS NewString Const ToS Concat StrMeasure], tail
    concat = all_instructions(function).grep(Luma::MIR::Concat).first
    assert_equal 4, concat.parts.length
    assert_equal concat.parts, concat.parts.sort_by(&:index), "部分の値は左から右の順に定義される"
  end

  def test_string_parts_get_no_to_s
    function = mir_function("def main: Int\n  s = \"a\"\n  bytesize(\"\#{s}\#{s}\")\nend\n")
    assert_empty(all_instructions(function).grep(Luma::MIR::ToS))
  end

  def test_builtins_become_str_measure
    function = mir_function("def main: Int\n  scalar_count(\"x\") + bytesize(\"y\")\nend\n")
    measures = all_instructions(function).grep(Luma::MIR::StrMeasure)
    assert_equal %i[scalar_count bytesize], measures.map(&:op)
    assert_equal(%i[Int Int], measures.map { |m| mir("1").types.name_of(m.type) })
  end

  def test_string_local_and_param_types_are_ref
    program = mir("def f(s: String): String\n  t = s\n  t\nend\ndef main: Int\n  bytesize(f(\"a\"))\nend\n")
    f = program.functions.first
    assert_equal([true, true], f.locals.map { |l| program.types.heap_ref?(l.type) })
    assert program.types.heap_ref?(f.return_type)
  end

  def test_division_trap_in_interpolation_keeps_the_cfg_edge
    function = mir_function("def main: Int\n  z = 0\n  bytesize(\"a\#{1 / z}\")\nend\n")
    assert_includes terminators(function).map(&:class), Luma::MIR::Trap
  end

  def test_string_mir_passes_the_verifier_in_both_forms
    text = "def pick(b: Bool): String\n  if b\n    \"y\"\n  else\n    \"n\"\n  end\nend\n" \
           "def main: Int\n  bytesize(pick(true))\nend\n"
    Luma::MIR::Verifier.new.verify(mir(text))
    Luma::MIR::Verifier.new.verify(ssa(text))
  end

  def test_printer_shows_ref_string_for_heap_types
    out = Luma::MIR::Printer.new.print(mir("def main: Int\n  bytesize(\"a\#{1}\")\nend\n"))
    assert_match(/v\d+ = new_string "a" : Ref\[String\]/, out)
    assert_match(/v\d+ = to_s v\d+ : Ref\[String\]/, out)
    assert_match(/v\d+ = concat v\d+, v\d+ : Ref\[String\]/, out)
    assert_match(/v\d+ = str_measure bytesize v\d+ : Int/, out)
  end
end
