# frozen_string_literal: true

require "minitest/autorun" unless defined?(Minitest::Test)
require "test_helper"

# Issue #11 受け入れ条件2〜6。根拠: compiler_blueprint 3.1/3.3/3.6、ADR 0005・0008・0009。
module ParserM4Helpers
  def parse(text) = Luma::Parser.new(lex(text)).parse

  def body(text) = parse("def f: Int\n#{text}\nend").items.first.body.to_s

  def expr(text) = parse(text).to_s

  def error_for(text)
    assert_raises(Luma::CompileError) { parse(text) }.diagnostic
  end

  def span_of(diag) = [diag.primary_span.start_byte, diag.primary_span.end_byte]
end

class ParserM4ExpressionTest < Minitest::Test
  include LumaTestHelper
  include ParserM4Helpers

  # --- 受け入れ条件: Bool/Unitリテラル(ADR 0008-2) ---
  def test_bool_and_unit_literals
    assert_equal "Program(Bool(true))", expr("true")
    assert_equal "Program(Bool(false))", expr("false")
    assert_equal "Program(Unit)", expr("()")
  end

  def test_unit_span_covers_both_parens
    span = parse("( )").items.first.span
    assert_equal [0, 3], [span.start_byte, span.end_byte]
  end

  def test_true_cannot_be_an_identifier
    assert_equal "LUMA-P003", error_for("def f: Int\ntrue = 1\nend").code
  end

  # --- 比較・論理の優先順位(ADR 0005-1) ---
  def test_precedence_or_and_equality_relational_additive
    assert_equal "Block(Or(Var(a), And(Var(b), Var(c))))", body("a || b && c")
    assert_equal "Block(And(Eq(Var(a), Var(b)), Ne(Var(c), Var(d))))", body("a == b && c != d")
    assert_equal "Block(Eq(Lt(Var(a), Var(b)), Gt(Var(c), Var(d))))", body("a < b == c > d")
    assert_equal "Block(Lt(Add(Var(a), Int(1)), Mul(Var(b), Int(2))))", body("a + 1 < b * 2")
    assert_equal "Block(Le(Neg(Var(a)), Var(b)))", body("-a <= b")
    assert_equal "Block(Ge(Var(a), Var(b)))", body("a >= b")
  end

  def test_and_or_are_left_associative
    assert_equal "Block(Or(Or(Var(a), Var(b)), Var(c)))", body("a || b || c")
    assert_equal "Block(And(And(Var(a), Var(b)), Var(c)))", body("a && b && c")
  end

  def test_comparison_is_non_associative
    d = error_for("def f: Int\na < b < c\nend")
    assert_equal "LUMA-P007", d.code
    assert_equal [17, 18], span_of(d) # 2つ目の `<`
    assert_equal "LUMA-P007", error_for("def f: Int\na == b != c\nend").code
  end

  def test_newline_after_binary_and_logical_operator_continues
    assert_equal "Block(And(Var(a), Var(b)))", body("a &&\n b")
    assert_equal "Block(Lt(Var(a), Var(b)))", body("a <\n b")
  end

  # --- 呼出しと変数参照(受け入れ条件4) ---
  def test_call_requires_parens_and_bare_name_is_variable
    assert_equal "Block(Call(f), Var(f))", body("f()\nf")
    assert_equal "Block(Call(f, Int(1), Add(Var(x), Int(2))))", body("f(1, x + 2)")
  end

  def test_call_args_allow_newlines_after_comma_and_inside_parens
    assert_equal "Block(Call(f, Int(1), Int(2)))", body("f(\n1,\n2\n)")
  end

  def test_nested_call_and_call_in_arithmetic
    assert_equal "Block(Add(Call(f, Call(g)), Int(1)))", body("f(g()) + 1")
  end

  def test_call_missing_close_paren_and_trailing_comma
    assert_equal "LUMA-P002", error_for("def f: Int\ng(1\nend").code
    assert_equal "LUMA-P001", error_for("def f: Int\ng(1,)\nend").code
  end

  def test_name_on_next_line_is_not_a_call
    assert_equal "Block(Var(f), Int(1))", body("f\n(1)")
  end

  # --- Span・不変性(受け入れ条件6) ---
  def test_all_nodes_have_span_and_are_frozen
    text = "def f(x: Int): Int\n y: Int = 1\n if x < y && true\n x = f(x - 1)\n end\n " \
           "while false\n end\n return ()\nend"
    walk = lambda do |node|
      assert_predicate node, :frozen?, node.class.name
      assert_kind_of Luma::Span, node.span, node.class.name
      Luma::ASTPrinter.children_of(node).each { |c| walk.call(c) }
    end
    walk.call(parse(text))
  end

  def test_def_span_and_name_positions
    node = parse("def f: Int\n1\nend").items.first
    assert_equal [0, 16], [node.span.start_byte, node.span.end_byte]
  end

  # --- 改行規則(受け入れ条件5) ---
  def test_newline_before_operator_does_not_continue_in_body
    assert_equal "Block(Var(a), Pos(Var(b)))", body("a\n+ b")
  end

  def test_stray_end_else_elsif_at_top_level_are_errors
    %w[end else elsif].each { |kw| assert_equal "LUMA-P001", error_for(kw).code, kw }
  end

  # --- 既存(M1)の挙動の維持 ---
  def test_legacy_single_expression_program_unchanged
    assert_equal "Program(Add(Int(1), Mul(Int(2), Int(3))))", expr("1 + 2 * 3")
    assert_equal "LUMA-P003", error_for("1\n2").code
    assert_equal "LUMA-P001", error_for(";").code
  end

  def test_identifier_alone_at_top_level_is_a_variable_expression
    assert_equal "Program(Var(x))", expr("x")
  end
end

class ParserM4StatementTest < Minitest::Test
  include LumaTestHelper
  include ParserM4Helpers

  # --- 代入・宣言(受け入れ条件2、ADR 0008-3) ---
  def test_assignment_and_declaration
    assert_equal "Block(Assign(x, Int(1)))", body("x = 1")
    assert_equal "Block(Declare(count, Int, Int(0)))", body("count: Int = 0")
    assert_equal "Block(Declare(ok, Bool, Bool(true)))", body("ok: Bool = true")
  end

  def test_declaration_requires_initial_value
    d = error_for("def f: Int\nx: Int\nend")
    assert_equal "LUMA-P005", d.code
  end

  def test_declaration_requires_type
    assert_equal "LUMA-P005", error_for("def f: Int\nx: = 1\nend").code
  end

  def test_newline_after_assign_continues
    assert_equal "Block(Assign(x, Int(1)))", body("x =\n 1")
  end

  def test_assignment_target_must_be_a_name
    assert_equal "LUMA-P003", error_for("def f: Int\n1 = 2\nend").code
  end

  # --- return ---
  def test_return_with_and_without_value
    assert_equal "Block(Return(Int(1)))", body("return 1")
    assert_equal "Block(Return())", body("return")
    assert_equal "Block(Return(), Int(1))", body("return\n1")
    assert_equal "Block(Return(), Int(1))", body("return; 1")
  end

  def test_return_before_end_has_no_value
    assert_equal "Program(Def(f, [], Unit, Block(Return())))", expr("def f: Unit\nreturn end")
  end

  # --- if / elsif / else(受け入れ条件3) ---
  def test_if_else_and_if_without_else
    assert_equal "Block(If(Var(c), Block(Int(1)), Block(Int(2))))", body("if c\n1\nelse\n2\nend")
    assert_equal "Block(If(Var(c), Block(Int(1))))", body("if c\n1\nend")
  end

  def test_elsif_is_nested_if_in_else
    got = body("if a\n1\nelsif b\n2\nelse\n3\nend")
    assert_equal "Block(If(Var(a), Block(Int(1)), Block(If(Var(b), Block(Int(2)), Block(Int(3))))))", got
    got = body("if a\n1\nelsif b\n2\nend")
    assert_equal "Block(If(Var(a), Block(Int(1)), Block(If(Var(b), Block(Int(2))))))", got
  end

  def test_if_as_expression
    assert_equal "Block(Assign(x, If(Var(c), Block(Int(1)), Block(Int(2)))))",
                 body("x = if c\n1\nelse\n2\nend")
    assert_equal "Block(Add(If(Var(c), Block(Int(1)), Block(Int(2))), Int(3)))",
                 body("if c\n1\nelse\n2\nend + 3")
  end

  def test_if_as_top_level_expression
    assert_equal "Program(If(Bool(true), Block(Int(1)), Block(Int(2))))", expr("if true\n1\nelse\n2\nend")
  end

  def test_if_inside_parens_keeps_separator_after_condition
    assert_equal "Block(Add(If(Var(c), Block(Int(1)), Block(Int(2))), Int(3)))",
                 body("(if c\n1\nelse\n2\nend) + 3")
  end

  def test_semicolons_separate_statements_and_no_trailing_semicolon_needed_before_closer
    assert_equal "Block(If(Var(c), Block(Int(1), Int(2)), Block(Int(3))))", body("if c; 1; 2 else 3 end")
    assert_equal "Block(Int(1), Int(2))", body("1; 2;")
  end

  def test_empty_bodies
    assert_equal "Block(If(Var(c), Block(), Block()))", body("if c\nelse\nend")
    assert_equal "Block(While(Var(c), Block()))", body("while c\nend")
  end

  def test_if_requires_separator_after_condition
    assert_equal "LUMA-P005", error_for("def f: Int\nif c 1 end\nend").code
  end

  def test_missing_end_of_if_and_else_after_else
    assert_equal "LUMA-P004", error_for("def f: Int\nif c\n1\nelse\n2\n").code
    assert_equal "LUMA-P004", error_for("def f: Int\nif c\n1\nelse\n2\nelse\n3\nend\nend").code
  end

  def test_elsif_after_else_is_rejected
    assert_equal "LUMA-P004", error_for("def f: Int\nif a\n1\nelse\n2\nelsif b\n3\nend\nend").code
  end

  def test_if_span_covers_through_end
    node = parse("def f: Int\nif c\n1\nend\nend").items.first.body.statements.first
    assert_equal [11, 21], [node.span.start_byte, node.span.end_byte]
  end

  # --- while ---
  def test_while
    assert_equal "Block(While(Lt(Var(i), Int(3)), Block(Assign(i, Add(Var(i), Int(1))))))",
                 body("while i < 3\ni = i + 1\nend")
  end

  def test_missing_end_of_while
    assert_equal "LUMA-P004", error_for("def f: Int\nwhile c\n1\n").code
  end
end

class ParserM4DefinitionTest < Minitest::Test
  include LumaTestHelper
  include ParserM4Helpers

  # --- def(受け入れ条件3) ---
  def test_def_with_params_and_body
    text = "def square(x: Int): Int\n  x * x\nend"
    assert_equal "Program(Def(square, [Param(x, Int)], Int, Block(Mul(Var(x), Var(x)))))", expr(text)
  end

  def test_def_zero_args_with_and_without_parens
    a = "Program(Def(main, [], Int, Block(Int(1))))"
    assert_equal a, expr("def main: Int\n1\nend")
    assert_equal a, expr("def main(): Int\n1\nend")
  end

  def test_def_multiple_params_and_newlines_in_params
    assert_equal "Program(Def(f, [Param(a, Int), Param(b, Bool)], Unit, Block()))",
                 expr("def f(\n a: Int,\n b: Bool\n): Unit\nend")
  end

  def test_multiple_defs_and_spec_example
    text = <<~LM
      def square(x: Int): Int
        x * x
      end

      def main: Int
        a = square(3)
        total = 0

        while total < a
          total = total + 1
        end

        total
      end
    LM
    program = parse(text)
    assert_equal %w[square main], program.items.map(&:name)
    assert_equal "Block(Assign(a, Call(square, Int(3))), Assign(total, Int(0)), " \
                 "While(Lt(Var(total), Var(a)), Block(Assign(total, Add(Var(total), Int(1))))), Var(total))",
                 program.items.last.body.to_s
  end

  def test_return_type_is_required
    assert_equal "LUMA-P005", error_for("def f(x: Int)\nx\nend").code
    assert_equal "LUMA-P005", error_for("def f\nend").code
  end

  def test_param_type_is_required
    assert_equal "LUMA-P005", error_for("def f(x): Int\nend").code
  end

  def test_def_name_must_be_identifier
    assert_equal "LUMA-P005", error_for("def 1: Int\nend").code
  end

  def test_missing_end_reports_p004_at_eof
    d = error_for("def f: Int\n1\n")
    assert_equal "LUMA-P004", d.code
    assert_equal [13, 13], span_of(d)
  end

  def test_def_only_at_top_level
    assert_equal "LUMA-P006", error_for("def f: Int\ndef g: Int\n1\nend\nend").code
  end

  def test_top_level_after_def_must_be_def
    d = error_for("def f: Int\n1\nend\n1 + 2")
    assert_equal "LUMA-P006", d.code
    assert_equal [17, 18], span_of(d)
  end
end
