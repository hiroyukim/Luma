# frozen_string_literal: true

require "minitest/autorun" unless defined?(Minitest::Test)
require "generic_fn_programs"

# Issue #21・#16 の受け入れ条件「型パラメータ構文のParser」: `def f[T]` と型適用 `f[Int](x)`。
# 根拠: ADR 0006 第3節(宣言 `def identity[T](x: T): T`、呼出しは型引数を明示)、ADR 0016 第1節(添字との区別)。
class GenericFnParserM7Test < Minitest::Test
  include GenericFnPrograms

  def items(text) = parse(text).items

  def call_in_main(expression) = items("def main: Int\n  #{expression}\nend\n").first.body.statements.first

  # --- 宣言(ADR 0006 3) ---

  def test_def_with_one_type_parameter
    definition = items(ID).first
    assert_equal "id", definition.name
    assert_equal ["T"], definition.type_params
    assert_equal "T", definition.params.first.type.name
  end

  def test_def_with_several_type_parameters_and_no_parentheses
    definition = items("def none_of[A, B]: Int\n  0\nend\n").first
    assert_equal %w[A B], definition.type_params
    assert_empty definition.params
  end

  def test_plain_def_has_no_type_parameters
    assert_empty items("def f(x: Int): Int\n  x\nend\n").first.type_params
  end

  def test_p005_type_parameter_must_start_uppercase
    diag = parse_error_of("def f[t](x: Int): Int\n  x\nend\n")
    assert_equal "LUMA-P005", diag.code
  end

  def test_p002_unclosed_type_parameter_list
    assert_equal "LUMA-P002", parse_error_of("def f[T(x: T): T\n  x\nend\n").code
  end

  # --- 型適用(ADR 0016 1: 識別子 `[...]` の直後の `(` は型適用つきの呼出し) ---

  def test_type_application_makes_a_call_with_type_arguments
    call = call_in_main("id[Int](3)")
    assert_kind_of Luma::AST::Call, call
    assert_equal "id", call.name
    assert_equal ["Int"], call.type_args.map(&:name)
    assert_equal 1, call.arguments.length
  end

  def test_type_application_with_nested_and_multiple_arguments
    call = call_in_main("f[Array[Int], Result[Int, String]](xs, 2)")
    assert_equal ["Array[Int]", "Result[Int, String]"], call.type_args.map(&:to_s)
    assert_equal 2, call.arguments.length
  end

  def test_type_application_span_covers_name_through_closing_paren
    text = "def main: Int\n  id[Int](3)\nend\n"
    call = items(text).first.body.statements.first
    assert_equal "id[Int](3)", text.byteslice(call.span.start_byte, call.span.length)
  end

  def test_plain_call_has_no_type_arguments
    assert_empty call_in_main("id(3)").type_args
  end

  # 添字は従来どおりIndex(ADR 0016 1)。直後に `(` が無い `x[...]` は型適用にならない。
  def test_index_is_still_an_index
    node = call_in_main("a[0]")
    assert_kind_of Luma::AST::Index, node
    assert_kind_of Luma::AST::Index, call_in_main("a[i + 1]")
    assert_kind_of Luma::AST::Index, call_in_main("a[Int]") # 型検査が名前解決で区別する
  end

  def test_index_of_an_index_chain_is_unaffected
    node = call_in_main("a[0][1]")
    assert_kind_of Luma::AST::Index, node
    assert_kind_of Luma::AST::Index, node.object
  end

  def test_call_result_can_be_indexed
    node = call_in_main("id[Array[Int]](xs)[2]")
    assert_kind_of Luma::AST::Index, node
    assert_equal ["Array[Int]"], node.object.type_args.map(&:to_s)
  end

  def test_p002_unclosed_type_arguments
    assert_equal "LUMA-P002", parse_error_of("def main: Int\n  id[Int(3)\nend\n").code
  end

  # --- ast 出力(観察) ---

  def test_ast_children_list_type_arguments_before_arguments
    children = Luma::ASTPrinter.children_of(call_in_main("id[Int](3)"))
    assert_equal [Luma::AST::TypeRef, Luma::AST::Int], children.map(&:class)
  end
end
