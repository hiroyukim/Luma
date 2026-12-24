# frozen_string_literal: true

require "ssa_verifier_helpers"

# 列挙型のMIRを手で組み立てるテストの補助(Issue #34)。SSAVerifierHelpers を取り込んだテストが使う。
# 型表には列挙型 Shape(Circle(Int) | Rect(Int, Int) | Empty) と Msg(Text(String) | Quit) を載せる。
module M8EnumIRHelpers
  def setup
    super
    @types = Luma::HIR::TypeTable.new(
      {}, [["Shape", [["Circle", [:Int]], ["Rect", %i[Int Int]], ["Empty", []]]],
           ["Msg", [["Text", [:String]], ["Quit", []]]]]
    )
    @int = @types.id_of(:Int)
    @bool = @types.id_of(:Bool)
    @str = @types.id_of(:String)
    @unit = @types.id_of(:Unit)
    @shape = @types.id_of(:Shape)
    @msg = @types.id_of(:Msg)
  end

  CTORS = { 0 => "Circle", 1 => "Rect", 2 => "Empty" }.freeze

  # コンストラクタ名は、型 Shape の宣言順(Circle・Rect・Empty)から決める。他の名前は `.with(constructor: ...)` で上書きする。
  def new_variant(dest, variant, fields, type: @shape)
    Luma::MIR::NewVariant.new(dest: value(dest), type: type, variant: variant,
                              constructor: CTORS.fetch(variant, "V#{variant}"), fields: fields.map { |f| value(f) },
                              span: @span)
  end

  def variant_test(dest, source, variant, type: @bool)
    Luma::MIR::IsVariant.new(dest: value(dest), type: type, value: value(source), variant: variant,
                             constructor: CTORS.fetch(variant, "V#{variant}"), span: @span)
  end

  def variant_field(dest, source, variant, index, type: @int)
    Luma::MIR::VariantField.new(dest: value(dest), type: type, value: value(source), variant: variant,
                                constructor: CTORS.fetch(variant, "V#{variant}"), index: index, span: @span)
  end

  def new_string(dest) = Luma::MIR::NewString.new(dest: value(dest), type: @str, value: "a", span: @span)
end
