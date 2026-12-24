# frozen_string_literal: true

require "m8_helpers"

# SSA検証器のテストで、壊したSSAを手で組み立てる補助(M = Luma::MIR を使う側で定義する)。
module SSAVerifierHelpers
  include M8Helpers

  M = Luma::MIR

  def setup
    @types = Luma::HIR::TypeTable.new
    @int = @types.id_of(:Int)
    @bool = @types.id_of(:Bool)
    @span = Luma::Span.new(source_id: 0, start_byte: 3, end_byte: 9)
  end

  def id(index) = Luma::BlockId.new(index)

  def value(index) = Luma::ValueId.new(index)

  def const(dest, type: @int, value: 1) = M::Const.new(dest: value(dest), type: type, value: value, span: @span)

  def ret(index) = M::Return.new(value: value(index), span: @span)

  def jump(target) = M::Jump.new(target: id(target), span: @span)

  def branch(cond, then_id, else_id)
    M::Branch.new(condition: value(cond), then_target: id(then_id), else_target: id(else_id), span: @span)
  end

  def phi(dest, sources, type: @int)
    M::Phi.new(dest: value(dest), type: type, sources: sources.to_h { |b, v| [id(b), value(v)] }, span: @span)
  end

  def block(index, instructions, terminator)
    M::Block.new(id: id(index), instructions: instructions, terminator: terminator)
  end

  def program(blocks, locals: [], params: [])
    symbol = Luma::SymbolId.new(0)
    function = M::Function.new(symbol: symbol, name: "main", params: params, locals: locals, return_type: @int,
                               blocks: blocks, entry: id(0), span: @span, form: :ssa)
    M::Program.new(types: @types, functions: [function], main: symbol, span: @span)
  end

  def code_of(prog) = diagnostic_of { M::Verifier.new.verify(prog) }.code

  # ひし形: bb0 -> bb1 | bb2 -> bb3(合流)。v0=Bool条件、v1/v2=各腕の値。
  def diamond(join_instructions, join_ret: 3, then_extra: [], else_extra: [])
    program([block(0, [const(0, type: @bool, value: true)], branch(0, 1, 2)),
             block(1, [const(1, value: 10)] + then_extra, jump(3)),
             block(2, [const(2, value: 20)] + else_extra, jump(3)),
             block(3, join_instructions, ret(join_ret))])
  end
end
