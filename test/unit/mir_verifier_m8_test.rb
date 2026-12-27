# frozen_string_literal: true

require "m8_helpers"
require "m4_programs"

# Issue #26 受け入れ条件2: MIR検証器(終端・到達可能性・ジャンプ先・ValueId使用)。
# 根拠: compiler_blueprint 6節・10節、ADR 0027 第4節(LUMA-M001〜M008)。壊したMIRを手で組み立てて拒否を確かめる。
class MIRVerifierM8Test < Minitest::Test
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

  def const(dest, type: @int, value: 1) = M::Const.new(dest: value(dest), type: type, value: value, span: @span)

  def ret(index) = M::Return.new(value: value(index), span: @span)

  def jump(target) = M::Jump.new(target: id(target), span: @span)

  def block(index, instructions, terminator)
    M::Block.new(id: id(index), instructions: instructions, terminator: terminator)
  end

  def program(blocks, entry: id(0), locals: [], return_type: @int)
    symbol = Luma::SymbolId.new(0)
    function = M::Function.new(symbol: symbol, name: "main", params: [], locals: locals, return_type: return_type,
                               blocks: blocks, entry: entry, span: @span)
    M::Program.new(types: @types, functions: [function], main: symbol, span: @span)
  end

  def code_of(prog) = diagnostic_of { M::Verifier.new.verify(prog) }.code

  def test_valid_program_passes
    prog = program([block(0, [const(0)], ret(0))])
    assert_same prog, M::Verifier.new.verify(prog)
  end

  def test_missing_terminator_is_m001
    assert_equal "LUMA-M001", code_of(program([block(0, [const(0)], nil)]))
  end

  def test_unreachable_block_is_m002
    prog = program([block(0, [const(0)], ret(0)), block(1, [const(1)], ret(1))])
    assert_equal "LUMA-M002", code_of(prog)
  end

  def test_jump_to_missing_block_is_m003
    assert_equal "LUMA-M003", code_of(program([block(0, [], jump(7))]))
  end

  def test_missing_entry_is_m003
    assert_equal "LUMA-M003", code_of(program([block(0, [const(0)], ret(0))], entry: id(5)))
  end

  def test_use_of_undefined_value_is_m004
    assert_equal "LUMA-M004", code_of(program([block(0, [], ret(3))]))
  end

  # 値が片方の分岐でしか定義されない場合は、合流後の使用を拒否する(全経路で定義済みでなければならない)。
  def test_value_defined_on_one_path_only_is_m004
    cond = M::Branch.new(condition: value(0), then_target: id(1), else_target: id(2), span: @span)
    prog = program([block(0, [const(0, type: @bool, value: true)], cond), block(1, [const(1)], jump(3)),
                    block(2, [], jump(3)), block(3, [], ret(1))])
    assert_equal "LUMA-M004", code_of(prog)
  end

  def test_value_defined_twice_is_m005
    assert_equal "LUMA-M005", code_of(program([block(0, [const(0), const(0)], ret(0))]))
  end

  def test_duplicate_block_id_is_m006
    assert_equal "LUMA-M006", code_of(program([block(0, [const(0)], jump(0)), block(0, [], ret(0))]))
  end

  def test_unknown_local_and_callee_are_m007
    load = M::LoadLocal.new(dest: value(0), type: @int, local: Luma::SymbolId.new(99), span: @span)
    assert_equal "LUMA-M007", code_of(program([block(0, [load], ret(0))]))
    call = M::Call.new(dest: value(0), type: @int, callee: Luma::SymbolId.new(42), name: "x", arguments: [],
                       span: @span)
    assert_equal "LUMA-M007", code_of(program([block(0, [call], ret(0))]))
  end

  def test_branch_on_int_and_wrong_return_type_are_m008
    cond = M::Branch.new(condition: value(0), then_target: id(1), else_target: id(1), span: @span)
    assert_equal "LUMA-M008", code_of(program([block(0, [const(0)], cond), block(1, [const(1)], ret(1))]))
    assert_equal "LUMA-M008", code_of(program([block(0, [const(0)], ret(0))], return_type: @bool))
  end

  def test_diagnostic_carries_the_instruction_span
    diagnostic = diagnostic_of { M::Verifier.new.verify(program([block(0, [], ret(3))])) }
    assert_equal bytes_of(@span), bytes_of(diagnostic.primary_span)
  end

  # 構築器の出力は常に検証を通る(代表プログラム)。
  def test_all_sample_programs_verify
    samples = M4Programs::VALUES.merge(M4ControlPrograms::VALUES).values.map(&:first) + M4TrapPrograms::TRAPS.values
    samples.each do |text|
      M::Verifier.new.verify(mir(text))
    end
  end
end
