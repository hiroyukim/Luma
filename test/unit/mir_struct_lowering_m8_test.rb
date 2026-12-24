# frozen_string_literal: true

require "m8_helpers"
require "m8_struct_programs"

# Issue #33 受け入れ条件1(MIRのlowering)。根拠: ADR 0013(評価順: フィールドは宣言順=左から右に評価してから生成)、
# ADR 0035 第2節(NewStruct/FieldGet。フィールドの書込みは言語に無い)、compiler_blueprint 6節・7節(ObjRefと即値の区別)。
class MIRStructLoweringM8Test < Minitest::Test
  include M8Helpers

  M = Luma::MIR
  P = M8StructPrograms::POINT

  def instructions(text) = all_instructions(mir_function(text))

  def test_construction_becomes_new_struct_with_values_in_declaration_order
    function = mir_function("#{P}def main: Int\n  p = P.new(x: 10, y: 20)\n  p.x\nend\n")
    new_struct = all_instructions(function).grep(M::NewStruct).first
    assert_equal 2, new_struct.fields.length
    assert_equal new_struct.fields, new_struct.fields.sort_by(&:index), "フィールドの値は左から右の順に定義される"
    consts = all_instructions(function).grep(M::Const).select { |c| new_struct.fields.include?(c.dest) }
    assert_equal [10, 20], consts.map(&:value)
  end

  def test_new_struct_dest_is_a_ref_type_named_by_the_struct
    program = mir("#{P}def main: Int\n  p = P.new(x: 1, y: 2)\n  p.x\nend\n")
    new_struct = all_instructions(program.functions.first).grep(M::NewStruct).first
    assert program.types.heap_ref?(new_struct.type)
    assert_equal :P, program.types.name_of(new_struct.type)
  end

  def test_field_read_becomes_field_get_with_index_name_and_field_type
    program = mir("#{M8StructPrograms::USER}def main: Int\n  u = User.new(name: \"a\", age: 3)\n  u.age\nend\n")
    get = all_instructions(program.functions.first).grep(M::FieldGet).first
    assert_equal [1, "age"], [get.index, get.field]
    assert_equal program.types.id_of(:Int), get.type
  end

  def test_field_read_of_a_string_field_has_a_ref_type
    text = "#{M8StructPrograms::USER}def main: Int\n  u = User.new(name: \"a\", age: 3)\n  bytesize(u.name)\nend\n"
    program = mir(text)
    get = all_instructions(program.functions.first).grep(M::FieldGet).first
    assert_equal program.types.id_of(:String), get.type
    assert_equal 0, get.index
  end

  def test_no_cfg_edges_are_added_and_trap_free
    function = mir_function("#{P}def main: Int\n  p = P.new(x: 1, y: 2)\n  p.x + p.y\nend\n")
    assert_equal [M::Return], terminators(function).map(&:class)
    assert_equal 1, function.blocks.length
  end

  def test_object_is_evaluated_before_the_read_and_fields_before_the_allocation
    text = "#{M8StructPrograms::TICK}#{P}def main: Int\n  log: Array[Int] = []\n  " \
           "P.new(x: tick(log, 1), y: tick(log, 2)).y\nend\n"
    kinds = instructions(text).map { |i| i.class.name.split("::").last }
    calls = kinds.each_index.select { |i| kinds[i] == "Call" }
    new_struct = kinds.index("NewStruct")
    assert_equal 2, calls.length
    assert_operator calls.max, :<, new_struct, "フィールドの式をすべて評価してから割り当てる"
    assert_operator new_struct, :<, kinds.index("FieldGet")
  end

  def test_struct_phi_uses_a_hidden_local_of_the_struct_type
    program = mir(M8StructPrograms::VALUES.fetch("struct phi from if").first)
    pick = program.functions.find { |f| f.name == "pick" }
    hidden = pick.locals.reject { |l| pick.params.include?(l.symbol) }
    assert_equal [program.types.id_of(:P)], hidden.map(&:type)
  end

  def test_struct_passed_to_a_call_is_a_value_id_not_a_copy
    function = mir_function("#{P}def f(p: P): Int\n  p.x\nend\ndef main: Int\n  f(P.new(x: 1, y: 2))\nend\n", "main")
    call = all_instructions(function).grep(M::Call).first
    new_struct = all_instructions(function).grep(M::NewStruct).first
    assert_equal [new_struct.dest], call.arguments
  end

  def test_struct_construction_is_not_a_struct_write
    all = M8StructPrograms::VALUES.values.map(&:first).flat_map { |t| all_instructions(mir_function(t)) }
    names = all.map { |i| i.class.name.split("::").last }.uniq
    refute(names.any? { |n| n.match?(/FieldSet|SetField/) }, "フィールドの書込み命令は作らない(ADR 0013: 不変)")
  end

  def test_printer_shows_struct_instructions
    out = M::Printer.new.print(mir("#{P}def main: Int\n  p = P.new(x: 1, y: 2)\n  p.y\nend\n"))
    assert_match(/^    v\d+ = new_struct v\d+, v\d+ : Ref\[P\]$/, out)
    assert_match(/^    v\d+ = get_field v\d+, 1 \(y\) : Int$/, out)
  end

  def test_every_program_survives_mir_and_ssa_verification
    M8StructPrograms::VALUES.each do |name, (text, _)|
      program = mir(text)
      M::Verifier.new.verify(program)
      M::Verifier.new.verify(M::SSABuilder.new.build(program))
      assert program, name
    end
  end
end
