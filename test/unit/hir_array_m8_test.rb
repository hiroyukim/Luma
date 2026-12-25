# frozen_string_literal: true

require "m8_helpers"

# Issue #32 受け入れ条件1・6(HIRのlowering: 配列リテラル・添字・push/set・型表、範囲外はH001)。
# 根拠: ADR 0017(配列の構文・意味)、ADR 0033(型表に配列型を足す)、compiler_blueprint 4節・12節 M8。
class HIRArrayM8Test < Minitest::Test
  include M8Helpers

  H = Luma::HIR

  def span_of(text, part, last: false)
    start = last ? text.rindex(part) : text.index(part)
    [start, start + part.length]
  end

  def main_body(text) = hir(text).functions.find { |f| f.name == "main" }.body

  def test_literal_lowers_to_array_lit_with_an_interned_ref_type
    program = hir("def main: Int\n  a = [1, 2, 3]\n  a[0]\nend\n")
    literal = find_node(program.functions.first.body, H::ArrayLit)
    assert_equal 3, literal.elements.length
    assert_equal :"Array[Int]", program.types.name_of(literal.type)
    assert_equal "Ref[Array[Int]]", program.types.display_name(literal.type)
  end

  def test_array_type_is_a_heap_ref_with_its_element_type
    types = hir("def main: Int\n  a = [1]\n  a[0]\nend\n").types
    array = types.id_of(:"Array[Int]")
    assert types.heap_ref?(array)
    refute types.heap_ref?(types.id_of(:Int))
    assert_equal types.id_of(:Int), types.element_of(array)
    assert_nil types.element_of(types.id_of(:Int))
  end

  def test_empty_literal_with_a_declared_type_has_no_elements
    literal = find_node(main_body("def main: Int\n  xs: Array[Int] = []\n  1\nend\n"), H::ArrayLit)
    assert_empty literal.elements
  end

  def test_index_push_and_set_become_their_own_nodes_with_the_call_span
    text = "def main: Int\n  a = [1]\n  a.push(2)\n  a.set(0, 3)\n  a[0]\nend\n"
    body = main_body(text)
    push = find_node(body, H::ArrayPush)
    set = find_node(body, H::ArraySet)
    index = find_node(body, H::Index)
    assert_equal span_of(text, "a.push(2)"), bytes_of(push.span)
    assert_equal span_of(text, "a.set(0, 3)"), bytes_of(set.span)
    assert_equal span_of(text, "a[0]", last: true), bytes_of(index.span)
    assert_equal :Unit, hir(text).types.name_of(push.type)
  end

  def test_nested_array_types_are_interned_inner_first_and_once
    types = hir("def main: Int\n  g = [[1], [2]]\n  g[0][0]\nend\n").types
    names = types.entries.map { |_id, name| name }
    assert_equal [:Int, :Bool, :Unit, :Never, :String, :"Array[Int]", :"Array[Array[Int]]"], names
    assert_equal types.id_of(:"Array[Int]"), types.element_of(types.id_of(:"Array[Array[Int]]"))
  end

  def test_array_of_string_uses_the_string_type_as_element
    types = hir("def main: Int\n  s = [\"a\"]\n  bytesize(s[0])\nend\n").types
    assert_equal types.id_of(:String), types.element_of(types.id_of(:"Array[String]"))
  end

  def test_hir_printer_shows_array_nodes_and_ref_types
    out = H::Printer.new.print(hir("def main: Int\n  a = [1]\n  a.push(2)\n  a.set(0, 3)\n  a[0]\nend\n"))
    assert_match(/^types: .*t5=Ref\[Array\[Int\]\]$/, out)
    assert_match(/array_lit : Ref\[Array\[Int\]\]\(t5\) \[\d+,\d+\)/, out)
    assert_match(/array_push : Unit\(t2\)/, out)
    assert_match(/array_set : Unit\(t2\)/, out)
    assert_match(/index : Int\(t0\)/, out)
  end

  # Issue #40(ADR 0052)で、each のdoブロックはHIRのEachになる(hir_block_m8_test.rb が詳しく検査する)。
  def test_each_block_is_lowered_to_an_each_node
    assert find_node(hir(EACH_BLOCK).functions.first.body, Luma::HIR::Each)
  end

  def test_array_of_bytes_is_rejected
    text = "def f(b: Array[Bytes]): Int\n  1\nend\ndef main: Int\n  1\nend\n"
    diagnostic = diagnostic_of { hir(text) }
    assert_equal "LUMA-H001", diagnostic.code
    assert_equal text.index("b: Array"), diagnostic.primary_span.start_byte
  end

  # 構造体は #33(ADR 0035)で対応した。Bytes を持つ構造体の配列は引き続き範囲外。
  def test_array_of_structs_with_a_bytes_field_is_rejected
    text = "struct P\n  x: Bytes\nend\ndef main: Int\n  a = [1]\n  1\nend\n"
    assert_equal "LUMA-H001", diagnostic_of { hir(text) }.code
  end

  def test_byte_array_builtin_is_still_rejected
    assert_equal "LUMA-H001", diagnostic_of { hir("def main: Int\n  a = byte_array(to_bytes(\"a\"))\n  1\nend\n") }.code
  end
end
