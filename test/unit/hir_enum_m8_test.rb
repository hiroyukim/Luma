# frozen_string_literal: true

require "m8_helpers"
require "m8_enum_programs"

# Issue #34 受け入れ条件1(HIRのlowering: 列挙型の生成・case/in・Option/Result・観察出力)。
# 根拠: ADR 0018(case/in・束縛のスコープ)、ADR 0019(Option/Result)、ADR 0039 第2節(HIRの節点)、compiler_blueprint 4節・12節 M8。
class HIREnumM8Test < Minitest::Test
  include M8Helpers

  H = Luma::HIR
  SHAPE = M8EnumPrograms::SHAPE
  AREA = M8EnumPrograms::AREA

  def main_body(text) = hir(text).functions.find { |f| f.name == "main" }.body

  def test_constructor_call_lowers_to_variant_new_with_payload_in_source_order
    text = "#{SHAPE}def main: Int\n  s = Rect(1, 2)\n  3\nend\n"
    program = hir(text)
    node = find_node(program.functions.last.body, H::VariantNew)
    assert_equal ["Rect", 1], [node.constructor, node.variant]
    assert_equal [1, 2], node.fields.map(&:value)
    assert_equal :Shape, program.types.name_of(node.type)
    start = text.index("Rect(1, 2)")
    assert_equal [start, start + 10], bytes_of(node.span)
  end

  def test_bare_constructor_lowers_to_variant_new_without_payload
    text = "#{SHAPE}def main: Int\n  s = Empty\n  3\nend\n"
    node = find_node(main_body(text), H::VariantNew)
    assert_equal ["Empty", 2, []], [node.constructor, node.variant, node.fields]
  end

  def test_prelude_constructors_lower_with_their_instance_type
    program = hir("def main: Int\n  o = Some(4)\n  n: Option[Int] = None\n  3\nend\n")
    nodes = []
    each_node(program.functions.last.body) { |n| nodes << n if n.is_a?(H::VariantNew) }
    assert_equal %w[Some None], nodes.map(&:constructor)
    assert_equal [0, 1], nodes.map(&:variant)
    assert_equal [:"Option[Int]"], nodes.map { |n| program.types.name_of(n.type) }.uniq
  end

  def test_case_lowers_to_case_with_arms_in_source_order
    text = "#{SHAPE}#{AREA}def main: Int\n  area(Circle(1))\nend\n"
    program = hir(text)
    node = find_node(program.functions.find { |f| f.name == "area" }.body, H::Case)
    assert_kind_of H::LocalGet, node.subject
    assert_equal [%w[Circle Rect Empty], [0, 1, 2], [1, 2, 0]],
                 [node.arms.map(&:constructor), node.arms.map(&:variant), node.arms.map { |arm| arm.bindings.length }]
    assert_equal :Int, program.types.name_of(node.type)
  end

  def test_else_arm_has_no_constructor
    text = "#{SHAPE}def main: Int\n  case Empty\n  in Circle(r)\n    r\n  else\n    42\n  end\nend\n"
    arms = find_node(main_body(text), H::Case).arms
    assert_equal ["Circle", nil], arms.map(&:constructor)
    assert_nil arms.last.variant
    assert_empty arms.last.bindings
  end

  def test_wildcard_binding_has_no_local_and_named_binding_has_a_typed_local
    text = "#{SHAPE}def main: Int\n  case Rect(5, 6)\n  in Rect(_, h)\n    h\n  else\n    0\n  end\nend\n"
    program = hir(text)
    arm = find_node(program.functions.last.body, H::Case).arms.first
    assert_nil arm.bindings.first
    local = program.functions.last.locals.find { |l| l.symbol == arm.bindings.last }
    assert_equal ["h", :Int], [local.name, program.types.name_of(local.type)]
  end

  def test_binding_of_a_ref_payload_has_the_ref_type
    text = "enum Msg\n  Text(String)\n  Quit\nend\ndef main: Int\n  case Text(\"a\")\n  " \
           "in Text(s)\n    bytesize(s)\n  " \
           "else\n    0\n  end\nend\n"
    program = hir(text)
    arm = find_node(program.functions.last.body, H::Case).arms.first
    local = program.functions.last.locals.find { |l| l.symbol == arm.bindings.first }
    assert_equal program.types.id_of(:String), local.type
  end

  # ADR 0018: 束縛は腕の中だけ。外側の同名ローカルは別のシンボルで、腕の後に元へ戻る。
  def test_binding_shadows_an_outer_local_with_a_fresh_symbol_and_restores_it
    text = "#{SHAPE}def main: Int\n  r = 100\n  x = case Circle(7)\n  in Circle(r)\n    r + 1\n  " \
           "else\n    0\n  end\n  x * 1000 + r\nend\n"
    function = hir(text).functions.last
    outer, inner = function.locals.select { |l| l.name == "r" }
    reads = []
    each_node(function.body) { |n| reads << n.symbol if n.is_a?(H::LocalGet) }
    assert_equal [inner.symbol, outer.symbol], [find_node(function.body, H::Case).arms.first.bindings.first, reads.last]
    assert_includes reads, inner.symbol, "腕の中は束縛を読む"
  end

  def test_case_node_span_is_the_whole_case_expression
    text = "#{SHAPE}def main: Int\n  case Empty\n  in Empty\n    1\n  else\n    2\n  end\nend\n"
    node = find_node(main_body(text), H::Case)
    start = text.index("case Empty")
    assert_equal [start, text.index("end\nend") + 3], bytes_of(node.span)
  end

  def test_observation_output_shows_enums_constructors_and_cases
    out = Luma::HIR::Printer.new.print(hir("#{SHAPE}#{AREA}def main: Int\n  area(Rect(1, 2))\nend\n"))
    assert_match(/^enums: Shape\(Circle\(Int\), Rect\(Int, Int\), Empty\)$/, out)
    assert_match(/t5=Ref\[Shape\]/, out)
    assert_match(/variant_new Rect : Ref\[Shape\]\(t5\)/, out)
    assert_match(/case : Int\(t0\)/, out)
    assert_match(/arm Rect\(w#s\d+, h#s\d+\) : Int\(t0\)/, out)
  end

  def test_case_in_expression_programs_with_the_prelude_lowers
    program = hir("case Some(3)\nin Some(x)\n  x\nin None\n  0\nend\n")
    assert find_node(program.functions.first.body, H::Case)
    assert_includes program.types.entries.map(&:last), :"Option[Int]"
  end
end
