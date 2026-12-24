# frozen_string_literal: true

require "minitest/autorun" unless defined?(Minitest::Test)
require "struct_helpers"
require "json"

# Issue #14(構造体)受け入れ条件: 構文。根拠: compiler_blueprint 3.4(公称型・不変フィールド)、3.6(構造体の構文)、
# ADR 0013(`.` によるフィールド参照、宣言の細部)。
class StructParserM5Test < Minitest::Test
  include StructHelpers

  def items(text) = parse(text).items

  # 3.6: `struct User` / `name: String` / `age: Int` / `end`
  def test_struct_declaration_nodes_and_spans
    struct = items(USER).first
    assert_instance_of Luma::AST::StructDef, struct
    assert_equal "User", struct.name
    assert_equal %w[name age], struct.fields.map(&:name)
    assert_equal(%w[String Int], struct.fields.map { |f| f.type.name })
    assert_equal [0, USER.rstrip.bytesize], [struct.span.start_byte, struct.span.end_byte]
  end

  def test_field_declaration_span_covers_name_and_type
    field = items(USER).first.fields.first
    assert_equal [USER.index("name"), USER.index("String") + 6], [field.span.start_byte, field.span.end_byte]
  end

  def test_struct_with_separators_and_empty_body
    assert_equal [], items("struct E\nend\ndef main: Int\n  0\nend\n").first.fields
    assert_equal %w[a b], items("struct P; a: Int; b: Int; end\ndef main: Int\n  0\nend\n").first.fields.map(&:name)
  end

  # struct と def は順序を問わず並べられる。
  def test_structs_and_defs_mix_in_any_order
    text = "def main: Int\n  0\nend\nstruct A\n  x: Int\nend\ndef f: Int\n  1\nend\n"
    assert_equal(%w[Def StructDef Def], items(text).map { |i| i.class.name.split("::").last })
  end

  # 3.6: `User.new(name: "A", age: 20)`
  def test_constructor_node
    node = items(with_user('u = User.new(name: "A", age: 20)')).last.body.statements.first.value
    assert_instance_of Luma::AST::StructNew, node
    assert_equal "User", node.name
    assert_equal %w[name age], node.inits.map(&:name)
    assert_equal ["A", 20], [node.inits[0].value.value, node.inits[1].value.value]
  end

  def test_constructor_span_covers_name_through_closing_paren
    text = with_user('u = User.new(name: "A", age: 20)')
    node = items(text).last.body.statements.first.value
    assert_equal [text.index("User.new"), text.index("20)") + 3], [node.span.start_byte, node.span.end_byte]
  end

  def test_constructor_allows_newlines_inside_parentheses_and_empty_args
    node = items("struct E\nend\ndef main: Int\n  E.new()\n  0\nend\n").last.body.statements.first
    assert_equal [], node.inits
    text = with_user("u = User.new(\n  name: \"A\",\n  age: 1\n)")
    assert_equal 2, items(text).last.body.statements.first.value.inits.length
  end

  def test_field_access_is_left_associative_postfix
    node = items(with_user("u.inner.age + 1")).last.body.statements.first
    assert_instance_of Luma::AST::Add, node
    outer = node.left
    assert_instance_of Luma::AST::FieldGet, outer
    assert_equal %w[age inner u], [outer.name, outer.object.name, outer.object.object.name]
  end

  def test_field_access_span_starts_at_the_receiver
    text = with_user("u.inner.age")
    outer = items(text).last.body.statements.first
    assert_equal [text.index("u.inner"), text.rindex("age") + 3], [outer.span.start_byte, outer.span.end_byte]
  end

  def test_field_access_binds_tighter_than_unary_minus_and_call_results
    node = items(with_user("-u.age")).last.body.statements.first
    assert_instance_of Luma::AST::Neg, node
    assert_instance_of Luma::AST::FieldGet, node.operand
    call = items(with_user("f(1).age")).last.body.statements.first
    assert_instance_of Luma::AST::FieldGet, call
    assert_instance_of Luma::AST::Call, call.object
  end

  # 3.4: フィールドは不変。代入構文は存在しない。
  def test_field_assignment_is_a_syntax_error
    diag = parse_error_of(with_user("u.age = 3"))
    assert_equal "LUMA-P003", diag.code
  end

  # 3.6: 括弧なしの引数付き呼出し・位置引数は導入しない。
  def test_positional_constructor_arguments_are_rejected
    assert_equal "LUMA-P005", parse_error_of(with_user('User.new("A", 20)')).code
    assert_equal "LUMA-P005", parse_error_of(with_user("User.new(name)")).code
  end

  def test_missing_end_and_bad_field_declarations
    assert_equal "LUMA-P004", parse_error_of("struct A\n  x: Int\n").code
    assert_equal "LUMA-P005", parse_error_of("struct A\n  x Int\nend\n").code
    assert_equal "LUMA-P005", parse_error_of("struct\nend\n").code
    assert_equal "LUMA-P005", parse_error_of("struct A\n  x: Int y: Int\nend\n").code
  end

  def test_struct_only_at_top_level
    diag = parse_error_of("def main: Int\n  struct A\n  end\n  0\nend\n")
    assert_equal "LUMA-P006", diag.code
  end

  def test_struct_is_a_keyword_and_dot_is_a_token
    assert_equal(%i[struct identifier dot identifier eof], lex("struct a.b").map(&:type).reject { |t| t == :newline })
    assert_equal "LUMA-L002", (begin
      lex("a ! b")
    rescue Luma::CompileError => e
      e.diagnostic.code
    end)
  end
end
