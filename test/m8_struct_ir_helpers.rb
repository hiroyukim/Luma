# frozen_string_literal: true

require "ssa_verifier_helpers"

# 構造体のMIRを手で組み立てるテストの補助(Issue #33)。SSAVerifierHelpers を取り込んだテストが使う。
# 型表には構造体 P(x: Int, name: String) と Q(p: P) を載せる。
module M8StructIRHelpers
  def setup
    super
    @types = Luma::HIR::TypeTable.new(P: [%w[x Int], %w[name String]], Q: [%w[p P]])
    @int = @types.id_of(:Int)
    @bool = @types.id_of(:Bool)
    @str = @types.id_of(:String)
    @unit = @types.id_of(:Unit)
    @p = @types.id_of(:P)
    @q = @types.id_of(:Q)
  end

  def new_struct(dest, fields, type: @p)
    Luma::MIR::NewStruct.new(dest: value(dest), type: type, fields: fields.map { |f| value(f) }, span: @span)
  end

  def field_get(dest, object, index, type: @int, field: nil)
    field ||= { 0 => "x", 1 => "name" }.fetch(index, "f#{index}")
    Luma::MIR::FieldGet.new(dest: value(dest), type: type, object: value(object), index: index, field: field,
                            span: @span)
  end

  def new_string(dest) = Luma::MIR::NewString.new(dest: value(dest), type: @str, value: "a", span: @span)
end
