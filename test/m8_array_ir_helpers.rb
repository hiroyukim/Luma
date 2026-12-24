# frozen_string_literal: true

require "ssa_verifier_helpers"

# 配列のMIRを手で組み立てるテストの補助(Issue #32)。SSAVerifierHelpers を取り込んだテストが使う。
module M8ArrayIRHelpers
  def setup
    super
    @arr = @types.id_of(:"Array[Int]")
    @str = @types.id_of(:String)
    @unit = @types.id_of(:Unit)
    @arr2 = @types.id_of(:"Array[Array[Int]]")
  end

  def new_array(dest, elements, type: @arr)
    Luma::MIR::NewArray.new(dest: value(dest), type: type, elements: elements.map { |e| value(e) }, span: @span)
  end

  def get(dest, array, index, type: @int)
    Luma::MIR::ArrayGet.new(dest: value(dest), type: type, array: value(array), index: value(index), span: @span)
  end

  def push(dest, array, element, type: @unit)
    Luma::MIR::ArrayPush.new(dest: value(dest), type: type, array: value(array), value: value(element), span: @span)
  end

  def set(dest, array, index, element, type: @unit)
    Luma::MIR::ArraySet.new(dest: value(dest), type: type, array: value(array), index: value(index),
                            value: value(element), span: @span)
  end

  def new_string(dest) = Luma::MIR::NewString.new(dest: value(dest), type: @str, value: "a", span: @span)
end
