# frozen_string_literal: true

require "m8_helpers"
require "m8_enum_programs"

# Issue #34 受け入れ条件1(MIRのlowering)。根拠: ADR 0018(case/inの評価順: 対象を1回評価、腕を上から、束縛は腕の中だけ)、
# ADR 0039 第2節(NewVariant/IsVariant/VariantField。分岐はCFGのBranchに展開)、compiler_blueprint 6節・7節。
class MIREnumLoweringM8Test < Minitest::Test
  include M8Helpers

  M = Luma::MIR
  SHAPE = M8EnumPrograms::SHAPE
  AREA = M8EnumPrograms::AREA

  AREA_PROGRAM = "#{SHAPE}#{AREA}def main: Int\n  area(Empty)\nend\n".freeze

  def instructions(text, name = "main") = all_instructions(mir_function(text, name))

  def test_constructor_becomes_new_variant_with_payload_in_source_order
    function = mir_function("#{SHAPE}def main: Int\n  s = Rect(10, 20)\n  3\nend\n")
    node = all_instructions(function).grep(M::NewVariant).first
    assert_equal ["Rect", 1], [node.constructor, node.variant]
    consts = all_instructions(function).grep(M::Const).select { |c| node.fields.include?(c.dest) }
    assert_equal [10, 20], consts.map(&:value)
    assert_equal node.fields, node.fields.sort_by(&:index), "payloadは左から右の順に定義される"
  end

  def test_new_variant_dest_is_a_ref_type_named_by_the_enum
    program = mir("#{SHAPE}def main: Int\n  s = Empty\n  1\nend\n")
    node = all_instructions(program.functions.first).grep(M::NewVariant).first
    assert program.types.heap_ref?(node.type)
    assert_equal :Shape, program.types.name_of(node.type)
    assert_empty node.fields
  end

  def test_case_becomes_is_variant_branches_and_variant_field_reads
    function = mir_function(AREA_PROGRAM, "area")
    all = all_instructions(function)
    tests = all.grep(M::IsVariant)
    assert_equal %w[Circle Rect], tests.map(&:constructor), "最後の腕は網羅済みなので判定しない"
    assert_equal [0, 1], tests.map(&:variant)
    fields = all.grep(M::VariantField)
    assert_equal([["Circle", 0], ["Rect", 0], ["Rect", 1]], fields.map { |f| [f.constructor, f.index] })
    assert_equal [Luma::TypeId.new(1)], tests.map(&:type).uniq, "IsVariantの結果はBool(t1)"
    assert_equal(2, terminators(function).count { |t| t.is_a?(M::Branch) })
  end

  def test_case_subject_is_evaluated_once_and_tested_by_every_arm
    text = "#{M8EnumPrograms::TICK}#{SHAPE}def mk(xs: Array[Int]): Shape\n  Circle(tick(xs, 1))\nend\n" \
           "def main: Int\n  log: Array[Int] = []\n  case mk(log)\n  in Circle(r)\n    r\n  in Rect(w, h)\n    0\n  " \
           "else\n    0\n  end\nend\n"
    all = instructions(text)
    assert_equal(1, all.grep(M::Call).count { |c| c.name == "mk" })
    subjects = (all.grep(M::IsVariant) + all.grep(M::VariantField)).map(&:value).uniq
    assert_equal 1, subjects.length, "全ての判定・取出しは同じ値(対象を1回評価した結果)を読む"
  end

  def test_else_arm_needs_no_test_and_a_wildcard_payload_is_not_read
    function = mir_function("#{SHAPE}def main: Int\n  case Empty\n  in Circle(r)\n    r\n  else\n    42\n  end\nend\n")
    assert_equal ["Circle"], all_instructions(function).grep(M::IsVariant).map(&:constructor)
    wildcard = mir_function("#{SHAPE}def main: Int\n  case Rect(5, 6)\n  in Rect(_, h)\n    h\n  else\n    0\n  end\n" \
                            "end\n")
    assert_equal [1], all_instructions(wildcard).grep(M::VariantField).map(&:index)
  end

  def test_payload_reads_happen_after_the_test_branch_never_before
    function = mir_function(AREA_PROGRAM, "area")
    entry = function.blocks.first
    assert_empty entry.instructions.grep(M::VariantField), "判定の前に取り出さない(R004を起こさない)"
    function.blocks.each do |block|
      next if block.instructions.grep(M::VariantField).empty?

      assert_empty block.instructions.grep(M::IsVariant), "取出しは判定済みの腕のブロックにある"
    end
  end

  def test_case_without_enum_value_result_joins_through_a_hidden_local
    program = mir("#{SHAPE}#{AREA}def main: Int\n  area(Empty)\nend\n")
    area = program.functions.find { |f| f.name == "area" }
    hidden = area.locals.reject { |l| area.params.include?(l.symbol) || !l.temp }
    assert_equal [program.types.id_of(:Int)], hidden.map(&:type)
  end

  def test_enum_phi_uses_a_hidden_local_of_the_enum_type
    program = mir(M8EnumPrograms::VALUES.fetch("enum phi from if").first)
    pick = program.functions.find { |f| f.name == "pick" }
    hidden = pick.locals.reject { |l| pick.params.include?(l.symbol) }
    assert_equal [program.types.id_of(:Shape)], hidden.map(&:type)
  end

  def test_all_arms_returning_leaves_no_unreachable_blocks
    program = mir(M8EnumPrograms::VALUES.fetch("all arms return").first)
    M::Verifier.new.verify(program)
    assert_operator program.functions.find { |f| f.name == "f" }.blocks.length, :>=, 3
  end

  def test_enum_passed_to_a_call_is_a_value_id_not_a_copy
    function = mir_function("#{SHAPE}#{AREA}def main: Int\n  area(Rect(1, 2))\nend\n")
    call = all_instructions(function).grep(M::Call).first
    node = all_instructions(function).grep(M::NewVariant).first
    assert_equal [node.dest], call.arguments
  end

  def test_enum_construction_is_not_a_write
    all = M8EnumPrograms::VALUES.values.map(&:first).flat_map { |t| all_instructions(mir_function(t)) }
    names = all.map { |i| i.class.name.split("::").last }.uniq
    refute(names.any? { |n| n.match?(/Set|Write/) && n.match?(/Variant/) }, "列挙型は不変。書込み命令は作らない")
  end

  def test_printer_shows_enum_instructions
    out = M::Printer.new.print(mir("#{SHAPE}#{AREA}def main: Int\n  area(Rect(1, 2)) + area(Empty)\nend\n"))
    assert_match(/^    v\d+ = new_variant Rect, v\d+, v\d+ : Ref\[Shape\]$/, out)
    assert_match(/^    v\d+ = is_variant v\d+, Circle : Bool$/, out)
    assert_match(/^    v\d+ = variant_field v\d+, Rect\.1 : Int$/, out)
    assert_match(/^    v\d+ = new_variant Empty : Ref\[Shape\]$/, out)
  end

  def test_every_program_survives_mir_and_ssa_verification
    M8EnumPrograms::VALUES.each do |name, (text, _)|
      program = mir(text)
      M::Verifier.new.verify(program)
      M::Verifier.new.verify(M::SSABuilder.new.build(program))
      assert program, name
    end
  end
end
