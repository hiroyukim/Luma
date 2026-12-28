# frozen_string_literal: true

require "minitest/autorun" unless defined?(Minitest::Test)
require "generic_programs"
require "tmpdir"
require "fileutils"

# Issue #16 `try(expr)` の受け入れ条件: Result返却関数内のみ、Okは中身取出し、Errは早期return、
# エラー型完全一致、末尾 ? は演算子にしない。根拠: compiler_blueprint 3.6(113行)、ADR 0016(T019〜T021)、ADR 0019。
class TryM6Test < Minitest::Test
  include GenericPrograms

  def fn(return_type, body)
    "#{TRY_FNS}def f: #{return_type}\n#{body.lines.map { |l| "  #{l}" }.join}end\n#{main_of('0')}"
  end

  # --- 構文 ---

  def test_try_parses_to_a_try_node_with_the_operand
    ast = parse(main_of("try(g(1))"))
    node = ast.items.first.body.statements.first
    assert_instance_of Luma::AST::Try, node
    assert_instance_of Luma::AST::Call, node.operand
  end

  def test_try_node_span_covers_the_whole_expression
    text = main_of("try(g(1))")
    node = parse(text).items.first.body.statements.first
    assert_equal "try(g(1))", text.byteslice(node.span.start_byte, node.span.length)
  end

  def test_try_is_a_reserved_word
    assert_equal :try, lex("try").first.type
  end

  def test_try_requires_parentheses
    assert_equal "LUMA-P005", parse_error_of(main_of("try g(1)")).code
  end

  def test_try_requires_an_operand
    assert_equal "LUMA-P001", parse_error_of(main_of("try()")).code
  end

  def test_ast_json_shows_try_with_its_operand
    out, err, status = run_luma("ast", write_source(main_of("try(g(1))")), "--json")
    assert_equal 0, status, err
    assert_includes out, '"type": "Try"'
  end

  # --- 末尾 ? は演算子ではない(3.6) ---

  def test_trailing_question_mark_is_not_an_operator
    diag = parse_error_of(main_of("g(1)?"))
    assert_equal "LUMA-L002", diag.code
  end

  # --- T019: Resultを返す関数の外 ---

  def test_t019_in_a_function_returning_int
    text = fn("Int", "try(positive(1))")
    diag = error_of(text)
    assert_equal "LUMA-T019", diag.code
    assert_equal "try(positive(1))", span_text(text, diag)
  end

  def test_t019_in_a_function_returning_option
    assert_equal "LUMA-T019", error_of(fn("Option[Int]", "Some(try(positive(1)))")).code
  end

  def test_t019_in_main_returning_int
    assert_equal "LUMA-T019", error_of("#{TRY_FNS}#{main_of('try(positive(1))')}").code
  end

  def test_t019_at_top_level_expression
    assert_equal "LUMA-T019", error_of("try(Ok(1))").code
  end

  # --- T021: エラー型の完全一致 ---

  def test_t021_error_type_mismatch_points_at_the_operand
    text = fn("Result[Int, Bool]", "x = try(positive(1))\nOk(x)")
    diag = error_of(text)
    assert_equal "LUMA-T021", diag.code
    assert_equal "positive(1)", span_text(text, diag)
  end

  def test_t021_no_implicit_conversion_between_error_types
    text = "def a: Result[Int, Int]\n  Ok(1)\nend\ndef f: Result[Int, String]\n  Ok(try(a()))\nend\n#{main_of('0')}"
    assert_equal "LUMA-T021", error_of(text).code
  end

  def test_ok_type_may_differ_when_error_types_match
    check(fn("Result[Bool, String]", "x = try(positive(1))\nOk(x > 0)"))
  end

  # --- 型 ---

  def test_t001_operand_must_be_a_result
    text = fn("Result[Int, String]", "x = try(5)\nOk(x)")
    diag = error_of(text)
    assert_equal "LUMA-T001", diag.code
    assert_equal "5", span_text(text, diag)
  end

  def test_try_has_the_ok_payload_type
    typed = check(fn("Result[Int, String]", "x = try(positive(1))\nOk(x)"))
    assign = typed.children.find { |d| d.node.name == "f" }.children.first.children.first
    assert_equal :Int, assign.children.first.type
  end

  # --- 実行時: 早期return(VMの形) ---

  def test_vm_uses_return_unwind_for_the_err_path
    ops = opcodes("#{TRY_FNS}#{main_of('value(inline(1, 2))')}")
    assert_includes ops, :RETURN_UNWIND
  end

  def test_return_unwind_leaves_caller_stack_intact
    # f は呼出し元の値(100)の上で try の Err を返す。呼出し元のスタックが壊れない。
    text = "#{TRY_FNS}#{main_of('100 + value(inline(0, 1))')}"
    assert_equal 100 - 12, run_vm(text).value
  end

  private

  def write_source(text)
    @dir ||= Dir.mktmpdir("luma-try")
    path = File.join(@dir, "t.lm")
    File.write(path, text)
    path
  end

  def teardown
    FileUtils.remove_entry(@dir) if @dir
  end
end
