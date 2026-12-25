# frozen_string_literal: true

require "m8_helpers"
require "m8_struct_programs"
require "interface_programs"

# Issue #33 受け入れ条件1・6(HIRのlowering: 構造体リテラル・フィールド読み・型表、範囲外はH001)。
# 根拠: ADR 0013(宣言・生成・参照・評価順・不変)、ADR 0035 第1・2節(型表に構造体型を足す)、compiler_blueprint 4節・12節 M8。
class HIRStructM8Test < Minitest::Test
  include M8Helpers

  H = Luma::HIR
  P = M8StructPrograms::POINT

  def main_body(text) = hir(text).functions.find { |f| f.name == "main" }.body

  # ADR 0035 第1節: Int=t0 Bool=t1 Unit=t2 Never=t3 String=t4 は変えず、構造体は宣言の順に t5 から割り当てる。
  def test_struct_types_are_interned_in_declaration_order_after_the_builtins
    types = hir("#{M8StructPrograms::TEAM}def main: Int\n  1\nend\n").types
    assert_equal(%i[Int Bool Unit Never String User Team], types.entries.map { |_id, name| name })
    assert_equal "Ref[User]", types.display_name(types.id_of(:User))
  end

  def test_struct_type_is_a_heap_ref_with_declared_fields
    types = hir("#{M8StructPrograms::USER}def main: Int\n  1\nend\n").types
    user = types.id_of(:User)
    assert types.heap_ref?(user)
    assert types.struct?(user)
    refute types.struct?(types.id_of(:Int))
    assert_equal [["name", types.id_of(:String)], ["age", types.id_of(:Int)]], types.fields_of(user)
    assert_equal 1, types.field_index(user, "age")
    assert_nil types.fields_of(types.id_of(:Int))
  end

  def test_struct_field_of_array_type_interns_the_array_type_first
    types = hir("#{M8StructPrograms::BAG}def main: Int\n  1\nend\n").types
    assert_equal(%i[Int Bool Unit Never String Array[Int] Bag], types.entries.map { |_id, name| name })
  end

  def test_construction_lowers_to_struct_new_with_fields_in_declaration_order
    text = "#{P}def main: Int\n  p = P.new(x: 1, y: 2)\n  p.y\nend\n"
    program = hir(text)
    node = find_node(program.functions.last.body, H::StructNew)
    assert_equal "P", node.name
    assert_equal [1, 2], node.fields.map(&:value)
    assert_equal :P, program.types.name_of(node.type)
    start = text.index("P.new(")
    assert_equal [start, text.index(")", start) + 1], bytes_of(node.span)
  end

  def test_field_read_lowers_to_field_get_with_the_member_span
    text = "#{P}def main: Int\n  p = P.new(x: 1, y: 2)\n  p.y\nend\n"
    node = find_node(main_body(text), H::FieldGet)
    assert_equal "y", node.name
    assert_equal :Int, hir(text).types.name_of(node.type)
    assert_equal [text.rindex("p.y"), text.rindex("p.y") + 3], bytes_of(node.span)
    assert_kind_of H::LocalGet, node.object
  end

  def test_chained_field_reads_nest_left_to_right
    text = "#{M8StructPrograms::TEAM}def main: Int\n  t = Team.new(lead: User.new(name: \"a\", age: 2), size: 1)\n  " \
           "t.lead.age\nend\n"
    outer = find_node(main_body(text), H::FieldGet)
    assert_equal "age", outer.name
    assert_equal "lead", outer.object.name
  end

  def test_struct_typed_params_locals_and_returns_use_the_struct_type
    program = hir("#{P}def id(p: P): P\n  p\nend\ndef main: Int\n  id(P.new(x: 1, y: 2)).x\nend\n")
    id = program.functions.first
    assert_equal program.types.id_of(:P), id.return_type
    assert_equal program.types.id_of(:P), id.locals.first.type
  end

  def test_array_of_structs_is_now_lowered
    types = hir("#{P}def main: Int\n  a = [P.new(x: 1, y: 2)]\n  a[0].x\nend\n").types
    assert_equal :"Array[P]", types.name_of(types.id_of(:"Array[P]"))
    assert_equal types.id_of(:P), types.element_of(types.id_of(:"Array[P]"))
  end

  def test_observation_output_lists_struct_declarations
    out = Luma::HIR::Printer.new.print(hir("#{M8StructPrograms::USER}def main: Int\n  1\nend\n"))
    assert_match(/^structs: User\(name: Ref\[String\], age: Int\)$/, out)
    assert_match(/t5=Ref\[User\]/, out)
  end

  def test_struct_new_and_field_get_are_printed
    out = Luma::HIR::Printer.new.print(hir("#{P}def main: Int\n  p = P.new(x: 1, y: 2)\n  p.y\nend\n"))
    assert_match(/struct_new P : Ref\[P\]\(t5\)/, out)
    assert_match(/field_get y : Int\(t0\)/, out)
  end

  # --- 範囲外は引き続き LUMA-H001 ---
  def reject(text)
    diagnostic = diagnostic_of { hir(text) }
    assert_equal "LUMA-H001", diagnostic.code
    diagnostic
  end

  def test_struct_with_a_bytes_field_is_rejected_at_the_field
    text = "struct B\n  data: Bytes\nend\ndef main: Int\n  1\nend\n"
    assert_equal text.index("data: Bytes"), reject(text).primary_span.start_byte
  end

  def test_struct_with_an_array_of_bytes_field_is_rejected
    reject("struct B\n  data: Array[Bytes]\nend\ndef main: Int\n  1\nend\n")
  end

  # 列挙型は #34(ADR 0039)で対応した。列挙型のフィールドを持つ構造体は通り、中身が範囲外(Bytes)の列挙型を持つ場合はH001。
  def test_struct_with_an_option_field_is_now_lowered_and_one_with_option_of_bytes_is_rejected
    assert hir("struct B\n  o: Option[Int]\nend\ndef main: Int\n  1\nend\n")
    reject("struct B\n  o: Option[Bytes]\nend\ndef main: Int\n  1\nend\n")
  end

  def test_directly_self_referential_struct_is_rejected
    reject("struct N\n  next: N\nend\ndef main: Int\n  1\nend\n")
  end

  # #42(ADR 0050)で、構造体へのimplは通る(範囲の線引きを移した)。
  def test_impl_for_a_struct_is_now_lowered
    assert hir("#{InterfacePrograms::SHAPE}#{InterfacePrograms::RECT}def main: Int\n  1\nend\n")
  end

  # Issue #40(ADR 0052)で、doブロックは対象になった。
  def test_each_block_over_a_struct_field_array_is_now_lowered
    text = "#{M8StructPrograms::BAG}def main: Int\n  b = Bag.new(items: [1], tag: \"t\")\n  s = 0\n  " \
           "b.items.each do |v|\n    s = s + v\n  end\n  s\nend\n"
    assert find_node(hir(text).functions.find { |f| f.name == "main" }.body, Luma::HIR::Each)
  end
end
