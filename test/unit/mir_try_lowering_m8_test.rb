# frozen_string_literal: true

require "m8_helpers"
require "m8_try_programs"

# Issue #38 受け入れ条件1・2(try の HIR/MIR lowering、MIR検証器・SSA・最適化器の分類表を通る、範囲外はH001)。
# 根拠: ADR 0019(脱糖: case e / in Ok(v) -> v / in Err(x) -> return Err(x))、ADR 0039(try はH001のままだった)、ADR 0041、
# compiler_blueprint 3.4・12節 M8。
class MIRTryLoweringM8Test < Minitest::Test
  include M8Helpers

  SRC = "#{M8TryPrograms::HALF}#{M8TryPrograms.src('def f(n: Int): Result[Int, String]', '  x = try(half(n))',
                                                   '  Ok(x + 1)', 'end')}#{M8TryPrograms.main('1')}".freeze

  def function(program, name) = program.functions.find { |f| f.name == name }

  def returns(function) = function.blocks.map(&:terminator).grep(Luma::MIR::Return)

  # --- HIR ---

  def test_hir_has_a_try_node_with_the_operand_and_the_function_return_type
    program = hir(SRC)
    node = find_node(function(program, "f").body, Luma::HIR::Try)
    assert_instance_of Luma::HIR::Try, node
    assert_instance_of Luma::HIR::Call, node.operand
    assert_equal program.types.id_of(:Int), node.type
    assert_equal function(program, "f").return_type, node.return_type
    assert_equal SRC.index("try(half(n))"), node.span.start_byte
    assert_equal "try(half(n))".bytesize, node.span.length
  end

  def test_hir_printer_shows_try
    out = Luma::HIR::Printer.new.print(hir(SRC))
    assert_match(/^\s+try : Int\(t0\)/, out)
  end

  # --- MIR ---

  def test_mir_branches_on_ok_and_reads_the_payload_of_each_side
    program = mir(SRC)
    instructions = all_instructions(function(program, "f"))
    assert_equal ["Ok"], instructions.grep(Luma::MIR::IsVariant).map(&:constructor)
    assert_equal %w[Ok Err].sort, instructions.grep(Luma::MIR::VariantField).map(&:constructor).sort
    assert_equal program.types.id_of(:Bool), instructions.grep(Luma::MIR::IsVariant).first.type
  end

  def test_err_is_rebuilt_as_the_function_return_type_and_returned_early
    f = function(mir(SRC), "f")
    instructions = all_instructions(f)
    err_field = instructions.grep(Luma::MIR::VariantField).find { |i| i.constructor == "Err" }
    rebuilt = instructions.grep(Luma::MIR::NewVariant).find { |i| i.constructor == "Err" }
    assert_equal f.return_type, rebuilt.type
    assert_equal [err_field.dest], rebuilt.fields
    assert_equal 2, returns(f).length, "早期return(Err)と通常の末尾return"
    assert(returns(f).any? { |r| r.value == rebuilt.dest })
  end

  def test_err_return_and_branch_are_at_the_try_span
    text = SRC
    f = function(mir(text), "f")
    span = text.index("try(half(n))")
    err_return = returns(f).find { |r| all_instructions(f).grep(Luma::MIR::NewVariant).any? { |i| i.dest == r.value && i.constructor == "Err" } }
    assert_equal [span, span + 12], bytes_of(err_return.span)
    branch = terminators(f).grep(Luma::MIR::Branch).first
    assert_equal [span, span + 12], bytes_of(branch.span)
  end

  def test_operand_is_evaluated_before_the_test_and_only_once
    f = function(mir(SRC), "f")
    calls = all_instructions(f).grep(Luma::MIR::Call).select { |c| c.name == "half" }
    assert_equal 1, calls.length
    tests = all_instructions(f).grep(Luma::MIR::IsVariant)
    assert_equal [calls.first.dest], tests.map(&:value)
  end

  def test_err_side_returns_in_its_own_block_without_a_join
    text = "#{M8TryPrograms::HALF}#{M8TryPrograms.src('def f(n: Int): Result[Int, String]',
                                                      '  Ok(n * 100 + try(half(n)))', 'end')}" \
           "#{M8TryPrograms.main('1')}"
    f = function(mir(text), "f")
    err_blocks = f.blocks.select { |b| b.instructions.any?(Luma::MIR::NewVariant) && b.terminator.is_a?(Luma::MIR::Return) }
    assert_equal 2, err_blocks.length, "Errの側と、末尾のOk(...)の側"
  end

  def test_verifier_ssa_verifier_and_optimizer_accept_try
    plain = mir(SRC)
    Luma::MIR::Verifier.new.verify(plain)
    ssa_program = Luma::MIR::SSABuilder.new.build(plain)
    Luma::MIR::Verifier.new.verify(ssa_program)
    opt = Luma::MIR::Optimizer.new.optimize(ssa_program).program
    Luma::MIR::Verifier.new.verify(opt)
    f = function(opt, "f")
    assert_equal 2, returns(f).length, "最適化後も早期returnを残す"
    kinds = all_instructions(f).map(&:class)
    assert_includes kinds, Luma::MIR::IsVariant
    assert_includes kinds, Luma::MIR::VariantField
  end

  def test_ok_type_unit_and_function_all_lower
    text = "def ping(n: Int): Result[Unit, String]\n  Ok(())\nend\n" \
           "def f(n: Int): Result[Int, String]\n  try(ping(n))\n  Ok(n)\nend\ndef main: Int\n  1\nend\n"
    Luma::MIR::Verifier.new.verify(mir(text))
  end

  # --- 範囲外は引き続きH001 ---

  def test_defer_and_do_remain_h001
    defer_text = "def work(log: Array[Int]): Int\n  defer do\n    log.push(1)\n  end\n  10\nend\n" \
                 "def main: Int\n  log: Array[Int] = []\n  work(log)\nend\n"
    assert_equal "LUMA-H001", diagnostic_of { hir(defer_text) }.code
    assert_equal "LUMA-H001", diagnostic_of { hir(EACH_BLOCK) }.code
  end

  def test_try_with_an_unsupported_result_type_is_h001_at_the_type
    text = "def g: Result[Bytes, String]\n  Err(\"x\")\nend\ndef main: Int\n  1\nend\n"
    assert_equal "LUMA-H001", diagnostic_of { hir(text) }.code
  end
end
