# frozen_string_literal: true

require "stringio"
require "m4_helpers"

# Issue #13 受け入れ条件1: 型付きASTからのコード生成(評価順・短絡)。根拠: compiler_blueprint 5節、3.3節、ADR 0011。
class CodegenM4Test < Minitest::Test
  include M4Helpers

  # 3.3節の例: ソース→バイトコードの対応
  def test_compile_takes_typed_tree_and_emits_entry_stub_then_functions
    program = compile(File.read(File.join(ROOT, "examples/functions.lm")))
    assert_equal %i[CALL HALT], program.instructions.first(2).map(&:opcode)
    assert_equal %w[square main], program.functions.map(&:name)
    assert_equal [[:Int], []], program.functions.map(&:params)
    assert_equal %i[Int Int], program.functions.map(&:return_type)
    assert_equal program.instructions.length, program.spans.length
  end

  def test_functions_are_laid_out_in_definition_order_after_entry_stub
    entries = compile(File.read(File.join(ROOT, "examples/functions.lm"))).functions.map(&:entry)
    assert_equal 2, entries.first
    assert_equal entries.sort, entries
  end

  def test_compile_accepts_typed_tree_directly
    typed = Luma::TypeChecker.new.check(parse("1 + 2"))
    assert_equal %i[CONST CONST ADD HALT], Luma::Compiler.new.compile(typed).instructions.map(&:opcode)
  end

  def test_compiled_program_passes_verifier
    %w[examples/functions.lm examples/arithmetic.lm].each do |path|
      prog = compile(File.read(File.join(ROOT, path)))
      assert_same prog, Luma::Bytecode::Verifier.new.verify(prog)
    end
  end

  def test_expression_mode_comparison_and_logic
    assert_equal %i[CONST CONST LT HALT], opcodes("1 < 2")
    assert_equal true, run_vm("1 < 2").value
    assert_equal false, run_vm("2 <= 1").value
    assert_equal true, run_vm("3 >= 3").value
    assert_equal true, run_vm("1 != 2").value
    assert_equal true, run_vm("true == true").value
    assert_equal :unit, run_vm("()").value
  end

  # 短絡: 右辺は評価されない(trapしない)。JUMP_IF_FALSEで表す。
  def test_short_circuit_and_or_skip_right_operand
    assert_includes opcodes("true && false"), :JUMP_IF_FALSE
    assert_equal false, run_vm("false && (1 / 0 == 0)").value
    assert_equal true, run_vm("true || (1 / 0 == 0)").value
  end
end
