# frozen_string_literal: true

require "m8_helpers"

# Issue #27 受け入れ条件(phi→辺上のコピーに戻す際のcritical edge分割)。根拠: compiler_blueprint 6節、ADR 0028 第5節。
# Loweringは、branchの先を必ず新しいブロックにするのでcritical edgeを作らない。手で組んだSSAで確かめる。
class CriticalEdgesM8Test < Minitest::Test
  include M8Helpers

  M = Luma::MIR

  def setup
    @types = Luma::HIR::TypeTable.new
    @int = @types.id_of(:Int)
    @bool = @types.id_of(:Bool)
    @span = Luma::Span.new(source_id: 0, start_byte: 0, end_byte: 1)
  end

  def id(index) = Luma::BlockId.new(index)

  def value(index) = Luma::ValueId.new(index)

  def const(dest, type, val) = M::Const.new(dest: value(dest), type: type, value: val, span: @span)

  def block(index, instructions, terminator)
    M::Block.new(id: id(index), instructions: instructions, terminator: terminator)
  end

  # bb0 -branch-> bb1 | bb2、bb1 -> bb2。bb0 -> bb2 は、後続が2つの辺が、前任が2つのブロックへ入るcritical edge。
  def program(condition)
    branch = M::Branch.new(condition: value(0), then_target: id(1), else_target: id(2), span: @span)
    phi = M::Phi.new(dest: value(3), type: @int, sources: { id(0) => value(1), id(1) => value(2) }, span: @span)
    blocks = [block(0, [const(0, @bool, condition), const(1, @int, 1)], branch),
              block(1, [const(2, @int, 2)], M::Jump.new(target: id(2), span: @span)),
              block(2, [phi], M::Return.new(value: value(3), span: @span))]
    symbol = Luma::SymbolId.new(0)
    function = M::Function.new(symbol: symbol, name: "main", params: [], locals: [], return_type: @int, blocks: blocks,
                               entry: id(0), span: @span, form: :ssa)
    M::Program.new(types: @types, functions: [function], main: symbol, span: @span)
  end

  def split_program(prog)
    split = M::CriticalEdges.split(prog.functions.first)
    M::Program.new(types: prog.types, functions: [split], main: prog.main, span: prog.span)
  end

  def test_split_inserts_a_jump_only_block_on_the_critical_edge
    split = split_program(program(true)).functions.first
    assert_equal 4, split.blocks.length
    inserted = split.blocks.last
    assert_empty inserted.instructions
    assert_equal [id(2)], inserted.terminator.successors
    assert_includes split.blocks.first.terminator.successors, inserted.id
  end

  def test_split_rekeys_the_phi_to_the_inserted_block
    split = split_program(program(true)).functions.first
    assert_equal [id(1), split.blocks.last.id], split.blocks[2].instructions.first.sources.keys.sort_by(&:index)
  end

  def test_split_result_verifies_and_keeps_the_value
    [[true, 2], [false, 1]].each do |condition, expected|
      assert_equal expected, run_interp_of(split_program(program(condition))).value
    end
  end

  def test_bytecode_generation_handles_the_critical_edge
    [[true, 2], [false, 1]].each do |condition, expected|
      assert_equal expected, run_vm_of(program(condition)).value
      assert_equal expected, run_interp_of(program(condition)).value
    end
  end

  def test_function_without_critical_edges_is_unchanged
    text = "def main: Int\n  x = 0\n  while x < 3\n    x = x + 1\n  end\n  x\nend\n"
    function = ssa_function(text)
    assert_equal function, M::CriticalEdges.split(function)
  end

  def test_split_is_idempotent
    once = M::CriticalEdges.split(program(true).functions.first)
    assert_equal once, M::CriticalEdges.split(once)
  end
end
