# frozen_string_literal: true

module Luma
  # 型の記号の規則(ADR 0017)。組込み型と構造体は :Int :User のような名前の記号、配列は要素の型の記号を
  # `Array[` と `]` で囲んだ記号(:"Array[Int]"、入れ子は :"Array[Array[Int]]")で表す。
  # 型検査・コード生成・Verifier・直列化が同じ表記を共有し、型の値を別クラスにしないための小さな部品。
  module Types
    PREFIX = "Array["

    module_function

    def array_of(element) = :"#{PREFIX}#{element}]"

    def array?(type)
      return false unless type.is_a?(Symbol)

      name = type.to_s
      name.start_with?(PREFIX) && name.end_with?("]") && name.length > PREFIX.length + 1
    end

    # 配列型の要素の型。配列型でなければnil。
    def element(type) = array?(type) ? type.to_s[PREFIX.length...-1].to_sym : nil
  end
end
