# frozen_string_literal: true

require "minitest/autorun" unless defined?(Minitest::Test)
require "module_programs"

# Issue #19 の受け入れ条件「修飾名の解決と未定義名の診断(code・Span付き)」。
# 根拠: compiler_blueprint 3.6節(名前解決は `App::name(...)`)、ADR 0023 第2節(名前解決の規則)・第3節(診断)。
class ModuleResolveM7Test < Minitest::Test
  include ModulePrograms

  def resolved(text) = Luma::Resolver.new.resolve(parse(text))

  def function_names(text) = resolved(text).items.grep(Luma::AST::Def).map(&:name)

  # --- 解決(ADR 0023 第2節) ---

  def test_module_functions_are_flattened_with_qualified_names
    assert_equal %w[Geometry::square Geometry::hyp2 Util::twice square main], function_names(PROGRAM)
  end

  def test_unqualified_call_inside_a_module_resolves_to_the_same_module
    hyp2 = resolved(PROGRAM).items.find { |i| i.name == "Geometry::hyp2" }
    calls = hyp2.body.statements.first.then { |add| [add.left, add.right] }
    assert_equal ["Geometry::square", "Geometry::square"], calls.map(&:name)
  end

  def test_top_level_function_with_the_same_name_is_a_different_function
    assert_equal PROGRAM_VALUE, both(PROGRAM).first.value
  end

  def test_unqualified_call_falls_back_to_top_level_and_builtins
    text = "def helper(x: Int): Int\n  x + 1\nend\n" \
           "module M\n  def f(s: String): Int\n    helper(bytesize(s))\n  end\nend\n#{main_of('M::f("ab")')}"
    assert_equal 3, both(text).first.value
  end

  def test_forward_reference_and_recursion_within_a_module
    text = "module M\n  def a(n: Int): Int\n    if n == 0\n      0\n    else\n      b(n - 1) + 1\n    end\n  end\n  " \
           "def b(n: Int): Int\n    a(n)\n  end\nend\n#{main_of('M::a(5)')}"
    assert_equal 5, both(text).first.value
  end

  def test_modules_may_call_each_other_regardless_of_order
    text = "module A\n  def f: Int\n    B::g() + 1\n  end\nend\nmodule B\n  def g: Int\n    10\n  end\nend\n" \
           "#{main_of('A::f()')}"
    assert_equal 11, both(text).first.value
  end

  def test_block_parameter_is_not_captured_by_a_module_function_of_the_same_name
    text = "module M\n  def block(x: Int): Int\n    1000\n  end\n  " \
           "def apply(x: Int, block: (Int) -> Int): Int\n    block(x)\n  end\nend\n" \
           "#{main_of('M::apply(2) do |v| v * 3 end')}"
    assert_equal 6, both(text).first.value
  end

  def test_resolution_does_not_change_the_parsed_ast
    ast = parse(PROGRAM)
    Luma::Resolver.new.resolve(ast)
    assert_instance_of Luma::AST::ModuleDef, ast.items.first
  end

  def test_module_functions_can_use_top_level_types
    text = "struct P\n  x: Int\nend\nmodule M\n  def get(p: P): Int\n    p.x\n  end\n  " \
           "def mk: P\n    P.new(x: 7)\n  end\nend\n" \
           "#{main_of('M::get(M::mk())')}"
    assert_equal 7, both(text).first.value
  end

  # --- 未定義名の診断(ADR 0023 第3節) ---

  def test_t046_undefined_module_points_at_the_module_name
    text = main_of("Nope::f(1)")
    diag = error_of(text)
    assert_equal "LUMA-T046", diag.code
    assert_equal "Nope", span_text(text, diag)
  end

  def test_t047_undefined_function_in_module_points_at_the_qualified_name
    text = "#{GEOMETRY}#{main_of('Geometry::cube(1)')}"
    diag = error_of(text)
    assert_equal "LUMA-T047", diag.code
    assert_equal "Geometry::cube", span_text(text, diag)
  end

  def test_t047_top_level_function_is_not_a_member_of_a_module
    text = "#{GEOMETRY}#{TOP_SQUARE}#{main_of('Geometry::main()')}"
    assert_equal "LUMA-T047", error_of(text).code
  end

  def test_unqualified_call_to_a_module_function_from_outside_is_undefined
    text = "#{GEOMETRY}#{main_of('hyp2(1, 2)')}"
    diag = error_of(text)
    assert_equal "LUMA-T002", diag.code
    assert_equal "hyp2(1, 2)", span_text(text, diag)
  end

  def test_t046_in_an_expression_program
    assert_equal "LUMA-T046", error_of("Nope::f(1)").code
  end

  def test_t047_inside_a_module_body
    text = "module M\n  def f: Int\n    M::g()\n  end\nend\n#{main_of('M::f()')}"
    diag = error_of(text)
    assert_equal "LUMA-T047", diag.code
    assert_equal "M::g", span_text(text, diag)
  end

  def test_types_inside_a_module_are_still_checked
    text = "module M\n  def f(x: Int): Int\n    x + true\n  end\nend\n#{main_of('M::f(1)')}"
    assert_equal "LUMA-T001", error_of(text).code
  end

  def test_argument_errors_use_the_qualified_name
    text = "#{GEOMETRY}#{main_of('Geometry::square(1, 2)')}"
    diag = error_of(text)
    assert_equal "LUMA-T009", diag.code
    assert_includes diag.message, "Geometry::square"
  end
end
