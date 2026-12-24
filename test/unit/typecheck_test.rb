# frozen_string_literal: true

require "minitest/autorun" unless defined?(Minitest::Test)
require "test_helper"

# Issue #12 受け入れ条件。根拠: compiler_blueprint 3.1/3.3/6、ADR 0005・0008・0010、docs/diagnostics.md。
module TypecheckHelpers
  def parse(text) = Luma::Parser.new(lex(text)).parse

  def check(text) = Luma::TypeChecker.new.check(parse(text))

  # 関数 f の本体を検査する。
  def check_body(text, ret: "Int", params: "")
    check("def f(#{params}): #{ret}\n#{text}\nend")
  end

  def diag(text)
    assert_raises(Luma::CompileError) { check(text) }.diagnostic
  end

  def diag_body(text, ret: "Int", params: "")
    diag("def f(#{params}): #{ret}\n#{text}\nend")
  end

  # 診断のSpanが指すソース断片。
  def snippet(text, diagnostic)
    s = diagnostic.primary_span
    text.byteslice(s.start_byte, s.end_byte - s.start_byte)
  end

  def assert_diag(code, text, expected_snippet)
    d = diag(text)
    assert_equal code, d.code
    assert_equal expected_snippet, snippet(text, d)
    d
  end
end

class TypecheckBasicsTest < Minitest::Test
  include LumaTestHelper
  include TypecheckHelpers

  # 3.1 初期型 Int/Bool/Unit
  def test_literal_types
    assert_equal :Int, check("1 + 2 * 3").type
    assert_equal :Bool, check("true").type
    assert_equal :Bool, check("1 < 2").type
    assert_equal :Unit, check("()").type
  end

  # 3.3 仕様の例がそのまま通る
  def test_spec_example_passes
    typed = check(File.read(File.join(ROOT, "examples/functions.lm")))
    assert_equal %i[Int Int], typed.children.map(&:type)
  end

  # 3.1 比較: Intの順序比較とInt/Boolの等値比較
  def test_equality_on_int_and_bool
    assert_equal :Bool, check("1 == 2").type
    assert_equal :Bool, check("true != false").type
    assert_equal :Bool, check("true && 1 < 2 || false").type
  end

  # 受け入れ: 暗黙の数値変換なし。T001
  def test_operand_type_mismatch_t001
    assert_diag("LUMA-T001", "1 + true", "true")
    assert_diag("LUMA-T001", "-true", "true")
    assert_diag("LUMA-T001", "true < 1", "true")
    assert_diag("LUMA-T001", "1 && true", "1")
    assert_diag("LUMA-T001", "1 == true", "true")
    assert_diag("LUMA-T001", "() == ()", "()")
  end
end

class TypecheckVariablesTest < Minitest::Test
  include LumaTestHelper
  include TypecheckHelpers

  # 3.1 最初の代入でローカルを束縛し型を推論する
  def test_inference_from_first_assignment
    body = check_body("x = 1\ny = x < 2\nx").children.first.children.last
    assert_equal %i[Unit Unit Int], body.children.map(&:type)
    assert_equal :Bool, body.children[1].children.first.type
  end

  def test_reassign_same_type_ok
    check_body("x = 1\nx = x + 1\nx")
  end

  # 受け入れ: 未定義名 T002(変数・関数)
  def test_undefined_variable_t002
    assert_diag("LUMA-T002", "def f: Int\ny\nend", "y")
    assert_diag("LUMA-T002", "def f: Int\ng(1)\nend", "g(1)")
    assert_diag("LUMA-T002", "def f: Int\nx = x + 1\nx\nend", "x")
  end

  def test_unknown_type_name_t002
    assert_diag("LUMA-T002", "def f(x: Foo): Int\n1\nend", "Foo")
    assert_diag("LUMA-T002", "def f: Str\n1\nend", "Str")
  end

  # 受け入れ: 未初期化の読み出し(全到達経路の事前代入)T003
  def test_uninitialized_read_after_partial_assignment_t003
    text = "def f(c: Bool): Int\nif c\nx = 1\nend\nx\nend"
    d = diag(text)
    assert_equal "LUMA-T003", d.code
    assert_equal "x", snippet(text, d)
  end

  def test_assigned_in_both_branches_ok
    check_body("if c\nx = 1\nelse\nx = 2\nend\nx", params: "c: Bool")
  end

  def test_assigned_in_one_branch_with_else_t003
    d = diag_body("if c\nx = 1\nelse\ny = 2\nend\nx", params: "c: Bool")
    assert_equal "LUMA-T003", d.code
  end

  def test_assigned_in_while_body_t003
    d = diag_body("while c\nx = 1\nend\nx", params: "c: Bool")
    assert_equal "LUMA-T003", d.code
  end

  def test_branch_that_returns_does_not_block_assignment
    check_body("if c\nreturn 0\nelse\nx = 2\nend\nx", params: "c: Bool")
  end

  def test_read_in_condition_before_assignment_t003
    d = diag_body("if c\nx = 1\nend\nwhile x < 2\nx = 3\nend\n0", params: "c: Bool")
    assert_equal "LUMA-T003", d.code
  end

  # 受け入れ: 型の異なる再代入 T004
  def test_retype_t004
    text = "def f: Int\nx = 1\nx = true\n0\nend"
    d = assert_diag("LUMA-T004", text, "x = true")
    assert_match(/Int/, d.message)
  end

  def test_retype_across_branches_t004
    d = diag_body("if c\nx = 1\nelse\nx = true\nend\n0", params: "c: Bool")
    assert_equal "LUMA-T004", d.code
  end

  def test_assign_to_param_wrong_type_t004
    assert_equal "LUMA-T004", diag_body("a = true\n0", params: "a: Int").code
  end

  # 3.3 明示的宣言と同一領域の再宣言 T005(ADR 0008-3)
  def test_explicit_declaration
    check_body("n: Int = 0\nn = n + 1\nn")
  end

  def test_redeclaration_t005
    assert_diag("LUMA-T005", "def f: Int\nn: Int = 0\nn: Int = 1\nn\nend", "n: Int = 1")
  end

  def test_declaration_after_implicit_assignment_t005
    assert_diag("LUMA-T005", "def f: Int\nx = 1\nx: Int = 2\nx\nend", "x: Int = 2")
  end

  def test_declaration_of_param_name_t005
    assert_equal "LUMA-T005", diag_body("a: Int = 1\na", params: "a: Int").code
  end

  # if/whileは領域を作らない(3.1): 分岐内の宣言も同じ領域
  def test_redeclaration_inside_if_t005
    assert_equal "LUMA-T005", diag_body("n: Int = 0\nif true\nn: Int = 1\nend\nn").code
  end

  def test_declared_type_mismatch_t001
    assert_diag("LUMA-T001", "def f: Int\nn: Bool = 1\n0\nend", "1")
  end

  def test_duplicate_param_and_function_t005
    assert_equal "LUMA-T005", diag("def f(a: Int, a: Int): Int\na\nend").code
    assert_equal "LUMA-T005", diag("def f: Int\n1\nend\ndef f: Int\n2\nend").code
  end

  # 関数・doブロックが新しい領域を作る: 別関数の同名ローカルは別
  def test_locals_are_per_function
    check("def f: Int\nx = 1\nx\nend\ndef g: Bool\nx = true\nx\nend")
  end
end

class TypecheckControlFlowTest < Minitest::Test
  include LumaTestHelper
  include TypecheckHelpers

  # 受け入れ: Bool以外の条件 T006
  def test_non_bool_if_condition_t006
    assert_diag("LUMA-T006", "def f: Int\nif 1\n2\nelse\n3\nend\nend", "1")
  end

  def test_non_bool_elsif_condition_t006
    assert_diag("LUMA-T006", "def f(c: Bool): Int\nif c\n1\nelsif 2\n3\nelse\n4\nend\nend", "2")
  end

  def test_non_bool_while_condition_t006
    assert_diag("LUMA-T006", "def f: Int\nwhile 0\n1\nend\n0\nend", "0")
  end

  # 受け入れ: elseなしifはUnit、else有りは両分岐型一致
  def test_if_without_else_is_unit
    body = check_body("if true\nx = 1\nend", ret: "Unit").children.first.children.last
    assert_equal :Unit, body.children.first.type
  end

  def test_if_with_else_has_branch_type
    check_body("if true\n1\nelse\n2\nend")
  end

  def test_if_branch_mismatch_t008
    text = "def f: Int\nif true\n1\nelse\ntrue\nend\nend"
    assert_diag("LUMA-T008", text, "if true\n1\nelse\ntrue\nend")
  end

  def test_if_without_else_non_unit_branch_t008
    d = diag_body("if true\n1\nend\n2")
    assert_equal "LUMA-T008", d.code
  end

  # ADR 0008-6: elsif はネストしたif/elseの糖衣
  def test_elsif_chain_types_must_match_t008
    d = diag_body("if a\n1\nelsif b\n2\nelse\ntrue\nend", params: "a: Bool, b: Bool")
    assert_equal "LUMA-T008", d.code
  end

  def test_elsif_chain_ok
    check_body("if a\n1\nelsif b\n2\nelse\n3\nend", params: "a: Bool, b: Bool")
  end

  def test_elsif_without_else_is_unit_t007_for_int_function
    assert_equal "LUMA-T007", diag_body("if a\nreturn 1\nelsif b\nreturn 2\nend", params: "a: Bool, b: Bool").code
  end

  def test_while_is_unit
    check_body("i = 0\nwhile i < 3\ni = i + 1\nend", ret: "Unit")
  end

  # 受け入れ: 戻り型不一致 T007
  def test_body_type_mismatch_t007
    assert_diag("LUMA-T007", "def f: Int\ntrue\nend", "true")
  end

  def test_return_type_mismatch_t007
    assert_diag("LUMA-T007", "def f: Int\nreturn true\nend", "true")
  end

  def test_bare_return_in_int_function_t007
    assert_diag("LUMA-T007", "def f: Int\nreturn\nend", "return")
  end

  def test_unit_function_with_value_body_t007
    assert_equal "LUMA-T007", diag("def f: Unit\n1\nend").code
  end

  def test_empty_body_is_unit
    check("def f: Unit\nend")
    assert_equal "LUMA-T007", diag("def f: Int\nend").code
  end

  def test_bare_return_in_unit_function_ok
    check_body("return", ret: "Unit")
  end

  # 受け入れ: 非Unit関数の全経路return欠落 T007(ADR 0008-6)
  def test_missing_return_path_t007
    d = diag_body("if c\nreturn 1\nend", params: "c: Bool")
    assert_equal "LUMA-T007", d.code
  end

  def test_all_branches_return_ok
    check_body("if c\nreturn 1\nelse\nreturn 2\nend", params: "c: Bool")
  end

  def test_return_then_tail_ok
    check_body("if c\nreturn 1\nend\n2", params: "c: Bool")
  end

  def test_while_without_trailing_expression_t007
    d = diag_body("i = 0\nwhile true\nreturn 1\nend", params: "")
    assert_equal "LUMA-T007", d.code
  end

  def test_return_inside_while_with_tail_ok
    check_body("i = 0\nwhile i < 3\nif i == 1\nreturn i\nend\ni = i + 1\nend\ni")
  end
end

class TypecheckCallsTest < Minitest::Test
  include LumaTestHelper
  include TypecheckHelpers

  DEFS = "def sq(x: Int): Int\nx * x\nend\n"

  # 受け入れ: 引数の個数・型検査
  def test_call_ok_and_type
    typed = check("#{DEFS}def g: Int\nsq(3)\nend")
    assert_equal :Int, typed.children.last.type
  end

  def test_arg_count_t009
    assert_diag("LUMA-T009", "#{DEFS}def g: Int\nsq(1, 2)\nend", "sq(1, 2)")
    assert_diag("LUMA-T009", "#{DEFS}def g: Int\nsq()\nend", "sq()")
  end

  def test_arg_type_t001
    assert_diag("LUMA-T001", "#{DEFS}def g: Int\nsq(true)\nend", "true")
  end

  def test_call_result_type_used
    assert_diag("LUMA-T001", "#{DEFS}def g: Bool\nsq(2) && true\nend", "sq(2)")
  end

  # 受け入れ: 再帰呼出し・前方参照・相互再帰
  def test_recursion
    check("def fact(n: Int): Int\nif n <= 1\n1\nelse\nn * fact(n - 1)\nend\nend")
  end

  def test_forward_and_mutual_reference
    check("def a(n: Int): Bool\nb(n)\nend\ndef b(n: Int): Bool\nn == 0 || a(n - 1)\nend")
  end

  def test_recursion_return_type_checked
    assert_equal "LUMA-T001", diag("def f(n: Int): Int\nf(n) && true\nend").code
  end

  # 関数名とローカル名は別の名前空間(裸の識別子は呼出しではない: 3.3)
  def test_bare_function_name_is_not_a_variable_t002
    assert_equal "LUMA-T002", diag("#{DEFS}def g: Int\nsq\nend").code
  end
end

class TypecheckResultTest < Minitest::Test
  include LumaTestHelper
  include TypecheckHelpers

  # 受け入れ: 型付きASTを返し、元ASTは変更しない
  TREE_SRC = "def f(x: Int): Bool\ny = x + 1\ny < 3\nend"

  def test_original_ast_unchanged
    program = parse(TREE_SRC)
    before = program.to_s
    typed = Luma::TypeChecker.new.check(program)
    assert_equal before, program.to_s
    assert_predicate program, :frozen?
    assert_same program, typed.node
  end

  def test_typed_tree_mirrors_ast
    typed = check(TREE_SRC)
    fn = typed.children.first
    body = fn.children.last
    assert_equal [:Unit, :Bool, %i[Unit Bool]], [typed.type, fn.type, body.children.map(&:type)]
    assert_equal :Int, body.children.first.children.first.type
  end

  def test_every_node_has_type
    typed = check(File.read(File.join(ROOT, "examples/functions.lm")))
    walk = lambda do |n|
      refute_nil n.type
      n.children.each { |c| walk.call(c) }
    end
    walk.call(typed)
  end

  # ADR 0005: 診断はstderr向けの Diagnostic。codeは安定、severityはerror
  def test_diagnostic_format
    text = "def f: Int\ntrue\nend"
    d = diag(text)
    assert_equal :error, d.severity
    assert_equal "test.lm:2:1: error[LUMA-T007]: #{d.message}", d.format(source(text))
  end
end
