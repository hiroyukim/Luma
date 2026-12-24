# frozen_string_literal: true

require "minitest/autorun" unless defined?(Minitest::Test)
require "array_helpers"

# Issue #14(Array)受け入れ条件: 構文。根拠: compiler_blueprint 3.4、3.6(配列の構文、改行規則)、
# ADR 0016 第1節(Indexとして読む)、ADR 0017(字句・リテラル・メソッド呼出し・型 Array[T])。
class ArrayParserM5Test < Minitest::Test
  include ArrayHelpers

  def body_of(text) = parse(main_of(text)).items.first.body.statements

  def test_lexer_has_bracket_tokens
    assert_equal %i[lbracket integer rbracket eof], lex("[1]").map(&:type)
  end

  # 3.6: `[1, 2, 3]`
  def test_array_literal
    node = parse("[1, 2, 3]").expression
    assert_instance_of Luma::AST::ArrayLit, node
    assert_equal [1, 2, 3], node.elements.map(&:value)
    assert_equal [0, 9], [node.span.start_byte, node.span.end_byte]
  end

  def test_empty_literal_and_nested_literal
    assert_equal [], parse("[]").expression.elements
    assert_instance_of Luma::AST::ArrayLit, parse("[[1], [2, 3]]").expression.elements.last
  end

  # 3.6 改行規則: `[` の内部と `,` の直後の改行は継続
  def test_newlines_inside_brackets_continue
    assert_equal [1, 2], parse("[\n1,\n2\n]").expression.elements.map(&:value)
  end

  def test_trailing_comma_is_rejected
    assert_equal "LUMA-P001", parse_error_of("[1, ]").code
  end

  def test_unclosed_bracket_is_rejected_at_the_end
    diag = parse_error_of("[1, 2")
    assert_equal "LUMA-P002", diag.code
    assert_equal [5, 5], [diag.primary_span.start_byte, diag.primary_span.end_byte]
  end

  # ADR 0016 第1節: 添字はIndex(対象, 式)
  def test_index_node_and_span
    node = parse("values[1 + 2]").expression
    assert_instance_of Luma::AST::Index, node
    assert_equal "values", node.object.name
    assert_instance_of Luma::AST::Add, node.index
    assert_equal [0, 13], [node.span.start_byte, node.span.end_byte]
  end

  def test_index_is_left_associative_and_mixes_with_fields
    node = parse("a[0][1]").expression
    assert_instance_of Luma::AST::Index, node.object
    mixed = parse("u.items[0]").expression
    assert_instance_of Luma::AST::Index, mixed
    assert_instance_of Luma::AST::FieldGet, mixed.object
  end

  def test_index_binds_tighter_than_unary_minus
    node = parse("-a[0]").expression
    assert_instance_of Luma::AST::Neg, node
    assert_instance_of Luma::AST::Index, node.operand
  end

  # ADR 0016 第1節: 型適用と同じ形 f[Int](x) もIndexとして読み始める(この単位では型適用に意味を与えない)
  def test_identifier_followed_by_bracket_is_an_index_of_a_variable
    node = parse("f[Int]").expression
    assert_instance_of Luma::AST::Index, node
    assert_instance_of Luma::AST::Var, node.index
  end

  # 3.6: `values.push(value)`
  def test_method_call_node
    node = parse("values.push(1 + 2)").expression
    assert_instance_of Luma::AST::MethodCall, node
    assert_equal "push", node.name
    assert_equal "values", node.object.name
    assert_equal 1, node.arguments.length
    assert_equal [0, 18], [node.span.start_byte, node.span.end_byte]
  end

  def test_method_call_without_arguments_and_chain_with_field
    assert_equal [], parse("xs.reset()").expression.arguments
    assert_instance_of Luma::AST::MethodCall, parse("u.items.push(1)").expression
  end

  def test_field_get_without_parenthesis_stays_a_field
    assert_instance_of Luma::AST::FieldGet, parse("u.age").expression
  end

  # ADR 0017: 型 Array[T]
  def test_type_reference_with_argument
    decl = body_of("xs: Array[Int] = []").first
    assert_equal "Array", decl.type.name
    assert_equal ["Int"], decl.type.args.map(&:name)
    nested = body_of("xs: Array[Array[String]] = []").first
    assert_equal ["String"], nested.type.args.first.args.map(&:name)
  end

  def test_array_type_in_params_returns_and_fields
    text = "struct S\n  items: Array[Int]\nend\ndef f(xs: Array[Int]): Array[Int]\n  xs\nend\n"
    items = parse(text).items
    assert_equal "Array", items[0].fields[0].type.name
    assert_equal %w[Array Array], [items[1].params[0].type.name, items[1].return_type.name]
  end

  def test_unclosed_type_argument_is_rejected
    assert_equal "LUMA-P002", parse_error_of("def f(xs: Array[Int): Int\n  0\nend\n").code
  end

  def test_ast_to_s_and_json
    assert_equal "ArrayLit(Int(1), Int(2))", parse("[1, 2]").expression.to_s
    assert_equal "Index(Var(a), Int(0))", parse("a[0]").expression.to_s
    assert_equal "MethodCall(Var(a), push, Int(1))", parse("a.push(1)").expression.to_s
  end

  def test_ast_json_of_method_call
    call = Luma::ASTPrinter.new(source("a.push(1)")).to_h(parse("a.push(1)"))[:children][0]
    assert_equal %w[MethodCall push], [call[:type], call[:name]]
    kinds = call[:children].map { |c| c[:type] }
    assert_equal %w[Var Int], kinds
  end
end
