# frozen_string_literal: true

require "minitest/autorun" unless defined?(Minitest::Test)
require "enum_helpers"
require "json"

# Issue #16 受け入れ条件: enum定義と case/in/else/end の構文。根拠: compiler_blueprint 3.4・3.6、
# ADR 0016 第2節(パターンの形)、ADR 0018(構文の暫定選択)。
class EnumParserM6Test < Minitest::Test
  include EnumHelpers

  def items(text) = parse(text).items

  # 3.6: enum は予約語、case と in も予約語。
  def test_keywords_are_reserved
    assert_equal %i[enum case in], lex("enum case in").map(&:type).first(3)
    assert_equal "LUMA-P005", parse_error_of("enum").code
  end

  # 3.6: `enum Name` / コンストラクタの並び / `end`
  def test_enum_declaration_nodes
    enum = items("#{SHAPE}def main: Int\n  0\nend\n").first
    assert_instance_of Luma::AST::EnumDef, enum
    assert_equal "Shape", enum.name
    assert_equal %w[Circle Rect Empty], enum.variants.map(&:name)
    assert_equal([1, 2, 0], enum.variants.map { |v| v.types.length })
    assert_equal "Int", enum.variants[1].types.last.name
  end

  def test_enum_span_covers_enum_through_end
    enum = items(SHAPE).first
    assert_equal [0, SHAPE.rstrip.bytesize], [enum.span.start_byte, enum.span.end_byte]
  end

  def test_variant_span_covers_name_and_arguments
    variant = items(SHAPE).first.variants[1]
    assert_equal [SHAPE.index("Rect"), SHAPE.index("Int)", SHAPE.index("Rect")) + 4],
                 [variant.span.start_byte, variant.span.end_byte]
  end

  def test_enum_with_separators_and_mixed_order_with_def_and_struct
    text = "def main: Int\n  0\nend\nenum E; A; B(Int); end\nstruct P\n  x: Int\nend\n"
    assert_equal(%w[Def EnumDef StructDef], items(text).map { |i| i.class.name.split("::").last })
    assert_equal %w[A B], items(text)[1].variants.map(&:name)
  end

  # 3.6: case / in Ok(value) / in Err(error) / end。腕は pattern と body を持つ。
  def test_case_nodes
    text = "#{SHAPE}def f(s: Shape): Int\n  case s\n  in Circle(r)\n    r\n  in Empty\n    0\n  " \
           "else\n    1\n  end\nend\n"
    node = items(text).last.body.statements.first
    assert_instance_of Luma::AST::Case, node
    assert_equal ["s", 3], [node.subject.name, node.arms.length]
    assert_nil node.arms.last.pattern # else
  end

  def test_pattern_names_and_bindings
    text = "#{SHAPE}def f(s: Shape): Int\n  case s\n  in Circle(r)\n    r\n  in Empty\n    0\n  end\nend\n"
    first, second = items(text).last.body.statements.first.arms.map(&:pattern)
    assert_equal ["Circle", %w[r]], [first.name, first.bindings.map(&:name)]
    assert_equal ["Empty", []], [second.name, second.bindings.map(&:name)]
  end

  def test_case_and_pattern_spans
    text = "#{SHAPE}def f(s: Shape): Int\n  case s\n  in Rect(w, h)\n    w\n  else\n    0\n  end\nend\n"
    node = items(text).last.body.statements.first
    assert_equal text.index("case s"), node.span.start_byte
    assert_equal text.rindex("end", text.rindex("end") - 1) + 3, node.span.end_byte
  end

  def test_pattern_and_binding_spans
    text = "#{SHAPE}def f(s: Shape): Int\n  case s\n  in Rect(w, h)\n    w\n  else\n    0\n  end\nend\n"
    pattern = items(text).last.body.statements.first.arms.first.pattern
    assert_equal "Rect(w, h)", slice(text, pattern)
    assert_equal(%w[w h], pattern.bindings.map { |b| slice(text, b) })
  end

  def slice(text, node) = text.byteslice(node.span.start_byte, node.span.length)

  # 3.6: end/else/elsif/in/EOF は現在の本体を終了する(腕の本体は in で終わる)。
  def test_arm_bodies_end_at_in_else_and_end
    text = "#{SHAPE}def f(s: Shape): Int\n  case s\n  in Circle(r)\n    a = 1\n    a + r\n  " \
           "in Empty\n    7\n  end\nend\n"
    arms = items(text).last.body.statements.first.arms
    assert_equal([2, 1], arms.map { |a| a.body.statements.length })
  end

  def test_case_is_an_expression_in_assignment_and_argument
    text = "#{SHAPE}def main: Int\n  v = case Empty\n  in Empty\n    4\n  else\n    5\n  end\n  v\nend\n"
    assert_instance_of Luma::AST::Case, items(text).last.body.statements.first.value
  end

  def test_nested_case_inside_arm
    text = "#{SHAPE}def f(s: Shape, t: Shape): Int\n  case s\n  in Empty\n    case t\n    in Empty\n      1\n    " \
           "else\n      2\n    end\n  else\n    3\n  end\nend\n"
    outer = items(text).last.body.statements.first
    assert_instance_of Luma::AST::Case, outer.arms.first.body.statements.first
    assert_equal 2, outer.arms.length
  end
end
