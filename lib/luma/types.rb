# frozen_string_literal: true

module Luma
  # 型の記号の規則(ADR 0017・0019)。組込み型と構造体は :Int :User のような名前の記号、配列は要素の型の記号を
  # `Array[` と `]` で囲んだ記号(:"Array[Int]"、入れ子は :"Array[Array[Int]]")で表す。単相化した列挙型は、型引数を
  # カンマ区切り(空白なし)で並べた記号(:"Option[Int]"、:"Result[Int,String]")で表す。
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

    # 型引数を持つ型の記号。引数はカンマ区切りで空白なし(:"Result[Int,String]")。引数が無ければ名前そのもの(ADR 0019)。
    def applied(name, args) = args.empty? ? name.to_sym : :"#{name}[#{args.join(',')}]"

    # 型の記号を [名前, 型引数の記号の列] に分ける。型引数を持たない(または形が不正な)型はnil。
    # 入れ子の `[ ]` の中のカンマでは区切らない。
    def split(type)
      text = type.to_s
      open = text.index("[")
      return nil unless open && text.end_with?("]") && open.positive?

      [text[0...open], split_arguments(text[(open + 1)...-1])]
    end

    def split_arguments(text)
      depth = 0
      parts = [+""]
      text.each_char do |char|
        depth += 1 if char == "["
        depth -= 1 if char == "]"
        if char == "," && depth.zero?
          parts << +""
        else
          parts.last << char
        end
      end
      parts.map(&:to_sym)
    end
  end
end
