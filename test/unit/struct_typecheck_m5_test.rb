# frozen_string_literal: true

require "minitest/autorun" unless defined?(Minitest::Test)
require "struct_helpers"

# Issue #14(構造体)受け入れ条件: 型検査。根拠: compiler_blueprint 3.4(公称型・不変フィールド)、3.1(型と等値比較)、
# 3.6(評価順)、ADR 0013。診断はcodeとSpanを検査する。
class StructTypecheckM5Test < Minitest::Test
  include StructHelpers

  def check(text) = Luma::TypeChecker.new.check(parse(text))

  def span_text(text, diag) = text.byteslice(diag.primary_span.start_byte, diag.primary_span.length)

  def test_valid_program_typechecks_with_field_types
    text = with_user("u = User.new(name: \"A\", age: 20)\nu.age + bytesize(u.name)")
    assert_equal :Unit, check(text).type
    main = check(text).children.last
    assert_equal :Int, main.type
  end

  def test_constructor_and_field_types
    text = with_user('User.new(name: "A", age: 20).age')
    get = check(text).children.last.children.first.children.first
    assert_equal :Int, get.type
    ctor = get.children.first
    assert_equal :User, ctor.type
    assert_equal %i[String Int], ctor.children.map(&:type)
  end

  def test_struct_as_param_return_declaration_and_nested_field
    text = <<~LUMA
      struct Point
        x: Int
        y: Int
      end
      struct Line
        from: Point
        to: Point
      end
      def make(a: Int): Line
        Line.new(from: Point.new(x: a, y: 0), to: Point.new(x: a + 1, y: 2))
      end
      def main: Int
        l: Line = make(3)
        l.to.x + l.from.y
      end
    LUMA
    assert_equal :Unit, check(text).type
  end

  def test_forward_reference_between_structs
    text = "struct A\n  b: B\nend\nstruct B\n  n: Int\nend\ndef main: Int\n  A.new(b: B.new(n: 7)).b.n\nend\n"
    assert_equal :Unit, check(text).type
  end

  # 3.4: 公称型。同じ形でも名前が違えば別の型。
  def test_nominal_typing
    text = "struct A\n  n: Int\nend\nstruct B\n  n: Int\nend\ndef f(a: A): Int\n  a.n\nend\n" \
           "def main: Int\n  f(B.new(n: 1))\nend\n"
    diag = error_of(text)
    assert_equal "LUMA-T001", diag.code
    assert_equal "B.new(n: 1)", span_text(text, diag)
  end

  def test_field_type_mismatch
    text = with_user("User.new(name: 1, age: 20)")
    diag = error_of(text)
    assert_equal "LUMA-T001", diag.code
    assert_equal "1", span_text(text, diag)
  end

  def test_constructor_field_errors
    missing = with_user('User.new(name: "A")')
    assert_equal ["LUMA-T014", 'User.new(name: "A")'], [error_of(missing).code, span_text(missing, error_of(missing))]
    unknown = with_user('User.new(name: "A", age: 1, mail: "x")')
    assert_equal ["LUMA-T014", 'mail: "x"'], [error_of(unknown).code, span_text(unknown, error_of(unknown))]
    dup = with_user('User.new(name: "A", name: "B", age: 1)')
    assert_equal "LUMA-T014", error_of(dup).code
    order = with_user('User.new(age: 1, name: "A")')
    assert_equal ["LUMA-T014", "age: 1"], [error_of(order).code, span_text(order, error_of(order))]
  end

  def test_unknown_struct_and_unknown_type_names
    text = with_user("Nope.new(a: 1)")
    assert_equal ["LUMA-T002", "Nope.new(a: 1)"], [error_of(text).code, span_text(text, error_of(text))]
    assert_equal "LUMA-T002", error_of("struct A\n  b: Missing\nend\ndef main: Int\n  0\nend\n").code
    assert_equal "LUMA-T002", error_of("def f(u: Nope): Int\n  0\nend\ndef main: Int\n  0\nend\n").code
  end

  def test_field_access_errors
    text = with_user("u = User.new(name: \"A\", age: 1)\nu.mail")
    diag = error_of(text)
    assert_equal ["LUMA-T015", "u.mail"], [diag.code, span_text(text, diag)]
    on_int = error_of(main_of("x = 1\nx.age"))
    assert_equal "LUMA-T001", on_int.code
  end

  # 3.1: 等値比較はIntとBool。構造体は比較・表示変換・条件に使えない。
  def test_struct_is_not_comparable_displayable_or_a_condition
    assert_equal "LUMA-T001", error_of(with_user("a = User.new(name: \"A\", age: 1)\na == a")).code
    assert_equal "LUMA-T001", error_of(with_user("a = User.new(name: \"A\", age: 1)\n\"\#{a}\"")).code
    assert_equal "LUMA-T006", error_of(with_user("a = User.new(name: \"A\", age: 1)\nif a\n  1\nelse\n  2\nend")).code
    assert_equal "LUMA-T001", error_of(with_user("a = User.new(name: \"A\", age: 1)\na + 1")).code
  end

  # 3.1: ローカルの型は再代入で変えられない。構造体型も同じ。
  def test_reassignment_keeps_struct_type
    body = "u = User.new(name: \"A\", age: 1)\nu = 3\n0"
    assert_equal "LUMA-T004", error_of(with_user(body)).code
  end
end
