# frozen_string_literal: true

require "m8_helpers"

# Issue #26 受け入れ条件1(HIR/MIR/ASTの型と役割を分離)と範囲外の拒否。
# 根拠: compiler_blueprint 4節(境界の表: TypeChecker→HIR)・10節、ADR 0027 第1・2節。
class HIRLoweringM8Test < Minitest::Test
  include M8Helpers

  SOURCE = <<~LUMA
    def square(x: Int): Int
      x * x
    end
    def main: Int
      a = square(3)
      ok = a > 5 && true
      if ok
        a
      else
        -a
      end
    end
  LUMA

  # 4節: 関数・ローカルはSymbolId、型はTypeId。名前の文字列で変数を識別しない。
  def test_functions_and_locals_have_distinct_symbol_ids
    program = hir(SOURCE)
    square, main = program.functions
    assert_instance_of Luma::SymbolId, square.symbol
    assert_equal main.symbol, program.main
    symbols = program.functions.flat_map { |f| [f.symbol, *f.locals.map(&:symbol)] }
    assert_equal symbols.uniq, symbols, "SymbolIdはプログラム全体で一意"
    assert_equal %w[x], square.locals.map(&:name)
    assert_equal square.params, square.locals.map(&:symbol)
  end

  def test_call_refers_to_callee_by_symbol_not_name_only
    program = hir(SOURCE)
    call = find_node(program.functions.last.body, Luma::HIR::Call)
    assert_equal program.functions.first.symbol, call.callee
  end

  # 4節: 未解決の型を次工程へ流さない。全ての式にTypeIdとSpanがある。
  def test_every_expression_has_type_id_and_span
    program = hir(SOURCE)
    each_node(program.functions.last.body) do |node|
      assert_instance_of Luma::TypeId, node.type
      assert_instance_of Luma::Span, node.span
    end
    assert_equal :Int, program.types.name_of(program.functions.last.return_type)
    assert_equal :Bool, program.types.name_of(find_node(program.functions.last.body, Luma::HIR::Logical).type)
  end

  # 5・7節: HIRは不変で、ASTのクラスを混ぜない。
  def test_hir_is_frozen_and_does_not_contain_ast_nodes
    program = hir(SOURCE)
    assert program.frozen?
    each_node(program.functions.last.body) do |node|
      assert node.frozen?
      assert_equal "Luma::HIR", node.class.name.rpartition("::").first
    end
  end

  def test_unary_plus_is_not_kept_and_elsif_is_nested_if
    text = "def main: Int\n  if false\n    1\n  elsif true\n    +2\n  else\n    3\n  end\nend\n"
    body = hir(text).functions.first.body
    outer = find_node(body, Luma::HIR::If)
    assert_instance_of Luma::HIR::If, outer.else_branch.statements.first
    assert_nil find_node(body, Luma::HIR::Unary)
  end

  def test_expression_program_becomes_main
    program = Luma::HIR::Lowering.new.lower(typed("1 + 2 * 3 < 8"))
    assert_equal ["main"], program.functions.map(&:name)
    assert_equal :Bool, program.types.name_of(program.functions.first.return_type)
  end

  # 範囲外は、安定したcode付きの「未対応」診断。常に成功するスタブにしない。
  # 文字列は #31 で対応した(hir_string_m8_test.rb)。Bytesを返す組込みは引き続き H001。
  def test_bytes_value_is_rejected_with_h001_at_its_span
    text = "def main: Int\n  s = to_bytes(\"hi\")\n  1\nend\n"
    diagnostic = diagnostic_of { hir(text) }
    assert_equal "LUMA-H001", diagnostic.code
    assert_operator diagnostic.primary_span.start_byte, :>=, text.index("s =")
  end

  # 構造体は #33(ADR 0035)で対応した。Bytes を持つ構造体は引き続き範囲外。
  def test_struct_with_a_bytes_field_is_rejected
    text = "struct P\n  x: Bytes\nend\ndef main: Int\n  1\nend\n"
    assert_equal "LUMA-H001", diagnostic_of { hir(text) }.code
  end

  def test_builtin_call_is_rejected_at_the_call
    text = "def main: Int\n  byte_length(to_bytes(\"a\"))\nend\n"
    assert_equal "LUMA-H001", diagnostic_of { hir(text) }.code
  end

  # Issue #41(ADR 0044): ジェネリックな関数は単相化後の実体で通る。範囲外(型パラメータ制約・interface)はH001のまま(test/unit/hir_generic_m8_test.rb)。
  def test_generic_function_template_is_not_an_unsupported_item
    text = "def id[T](x: T): T\n  x\nend\ndef main: Int\n  id[Int](1)\nend\n"
    assert_equal %w[id[Int] main], hir(text).functions.map(&:name).sort
  end
end
