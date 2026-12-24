# frozen_string_literal: true

require "minitest/autorun" unless defined?(Minitest::Test)
require "enum_helpers"

# Issue #16 受け入れ条件: 列挙型・case/in の型検査(正常系と式としての値)。
# 根拠: compiler_blueprint 3.4(列挙型は公称型、case/in)、ADR 0016 第2節、ADR 0018。
class EnumTypecheckM6Test < Minitest::Test
  include EnumHelpers

  # --- 正常系 ---

  def test_valid_program_and_case_type
    text = with_shape("area(Circle(2)) + area(Rect(3, 4))")
    assert_equal :Unit, check(text).type
    area = check(text).children.first
    assert_equal :Int, area.children.first.children.first.type
  end

  def test_constructor_types_are_the_enum_type
    arg = main_call_argument(with_shape("area(Rect(1, 2))"))
    assert_equal :Shape, arg.type
    assert_equal %i[Int Int], arg.children.map(&:type)
    assert_equal :Shape, main_call_argument(with_shape("area(Empty)")).type
  end

  # main の本体(Block)の最初の式 `area(...)` の最初の引数。
  def main_call_argument(text)
    check(text).children.last.children.first.children.first.children.first
  end

  def test_binding_has_payload_type_and_is_usable_in_arm
    text = "enum Msg\n  Text(String)\n  Num(Int)\nend\ndef f(m: Msg): Int\n  case m\n  in Text(s)\n    " \
           "bytesize(s)\n  in Num(n)\n    n + 1\n  end\nend\n#{main_of('f(Num(1))')}"
    assert_equal :Unit, check(text).type
  end

  # ADR 0016: `_` はコンストラクタの引数の位置で値を捨てる。
  def test_wildcard_in_argument_position
    assert_equal :Unit, check(prog(arm("Circle(_)") + arm("Rect(_, h)", "h") + arm("Empty", "0"))).type
  end

  # 3.4: else は網羅の代わりになる。
  def test_else_covers_missing_constructors
    assert_equal :Unit, check(prog("#{arm('Circle(r)', 'r')}  else\n    0\n")).type
  end

  # ADR 0016: case は式。全腕の型が一致し、値は選ばれた腕の末尾式。
  def test_case_as_expression_with_other_types
    text = "#{SHAPE}def name(s: Shape): String\n  case s\n  in Circle(_)\n    \"c\"\n  in Rect(_, _)\n    \"r\"\n  " \
           "in Empty\n    \"e\"\n  end\nend\n#{main_of('bytesize(name(Empty))')}"
    assert_equal :Unit, check(text).type
  end

  def test_arm_that_returns_does_not_constrain_the_type
    text = prog(arm("Circle(r)", "return r") + arm("Rect(w, h)", "w * h") + arm("Empty", "0"))
    assert_equal :Unit, check(text).type
  end

  def test_variable_assigned_in_every_arm_is_assigned_after
    text = "#{SHAPE}def f(s: Shape): Int\n  case s\n  in Empty\n    x = 1\n  else\n    x = 2\n  end\n  x\nend\n" \
           "#{main_of('0')}"
    assert_equal :Unit, check(text).type
  end

  def test_enum_is_a_value_type_for_params_returns_fields_and_locals
    text = "#{SHAPE}struct Box\n  shape: Shape\nend\ndef make: Box\n  Box.new(shape: Circle(1))\nend\n" \
           "def main: Int\n  b: Box = make()\n  s: Shape = b.shape\n  area(s)\nend\n#{AREA}"
    assert_equal :Unit, check(text).type
  end

  def test_forward_reference_between_enum_and_struct
    text = "struct Box\n  e: E\nend\nenum E\n  A(Box)\n  B\nend\ndef main: Int\n  0\nend\n"
    assert_equal :Unit, check(text).type
  end
end
