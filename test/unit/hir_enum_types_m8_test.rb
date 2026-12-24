# frozen_string_literal: true

require "m8_helpers"
require "m8_enum_programs"

# Issue #34 受け入れ条件1(HIRの型表: 列挙型・Option/Result・再帰・構造体との相互参照)。
# 根拠: ADR 0018(列挙型)、ADR 0019(Option/Result)、ADR 0039 第1節(型表に列挙型を足す)、compiler_blueprint 4節。
class HIREnumTypesM8Test < Minitest::Test
  include M8Helpers

  SHAPE = M8EnumPrograms::SHAPE

  def test_enum_types_are_interned_in_declaration_order_after_the_builtins
    types = hir("#{SHAPE}enum Msg\n  Text(String)\n  Quit\nend\ndef main: Int\n  1\nend\n").types
    assert_equal(%i[Int Bool Unit Never String Shape Msg], types.entries.map { |_id, name| name })
    assert_equal "Ref[Shape]", types.display_name(types.id_of(:Shape))
  end

  def test_enum_type_is_a_heap_ref_with_declared_variants
    types = hir("#{SHAPE}def main: Int\n  1\nend\n").types
    shape = types.id_of(:Shape)
    assert types.heap_ref?(shape)
    assert types.enum?(shape)
    refute types.enum?(types.id_of(:Int))
    refute types.struct?(shape)
    int = types.id_of(:Int)
    assert_equal [["Circle", [int]], ["Rect", [int, int]], ["Empty", []]], types.variants_of(shape)
    assert_equal 1, types.variant_index(shape, "Rect")
    assert_nil types.variant_index(shape, "Nope")
    assert_nil types.variants_of(int)
    assert_equal [shape], types.enum_ids
  end

  def test_option_and_result_instances_are_interned_on_use
    types = hir("def f(o: Option[Int]): Result[Int, String]\n  Ok(1)\nend\ndef main: Int\n  1\nend\n").types
    names = types.entries.map { |_id, name| name }
    assert_includes names, :"Option[Int]"
    assert_includes names, :"Result[Int,String]"
    result = types.id_of(:"Result[Int,String]")
    assert_equal %w[Ok Err], types.variants_of(result).map(&:first)
    assert_equal "Ref[Option[Int]]", types.display_name(types.id_of(:"Option[Int]"))
  end

  def test_recursive_enum_refers_to_its_own_type_id
    types = hir("#{M8EnumPrograms::LIST}def main: Int\n  1\nend\n").types
    list = types.id_of(:List)
    assert_equal [["Nil", []], ["Cons", [types.id_of(:Int), list]]], types.variants_of(list)
  end

  def test_enum_payload_of_array_type_interns_the_array_type_first
    types = hir("enum E\n  A(Array[Int])\nend\ndef main: Int\n  1\nend\n").types
    assert_equal(%i[Int Bool Unit Never String Array[Int] E], types.entries.map { |_id, name| name })
  end

  def test_array_of_enums_and_struct_with_an_enum_field_are_now_interned
    types = hir("#{SHAPE}struct Box\n  s: Shape\nend\ndef main: Int\n  xs = [Empty]\n  xs[0]\n  1\nend\n").types
    assert_equal types.id_of(:Shape), types.element_of(types.id_of(:"Array[Shape]"))
    assert_equal types.id_of(:Shape), types.fields_of(types.id_of(:Box)).first.last
  end

  def test_struct_and_enum_that_contain_each_other_through_the_enum_are_interned
    text = "struct Node\n  next: Link\n  n: Int\nend\nenum Link\n  Nil\n  To(Node)\nend\ndef main: Int\n  1\nend\n"
    types = hir(text).types
    assert types.struct?(types.id_of(:Node))
    assert types.enum?(types.id_of(:Link))
    assert_equal types.id_of(:Link), types.fields_of(types.id_of(:Node)).first.last
    assert_equal [types.id_of(:Node)], types.variants_of(types.id_of(:Link)).last.last
  end
end
