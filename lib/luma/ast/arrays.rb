# frozen_string_literal: true

module Luma
  module AST
    # 配列リテラル `[e1, e2]`。elementsはソース順(=評価順)の式の列。空配列も許す(ADR 0017)。
    ArrayLit = Struct.new(:elements, :span, keyword_init: true) do
      def initialize(**)
        super
        freeze
      end

      def to_s = "ArrayLit(#{elements.join(', ')})"
    end

    # 添字 `object[index]`。型適用 `f[Int](x)` と同じ形で、意味は型検査が名前解決で決める(ADR 0016)。
    Index = Struct.new(:object, :index, :span, keyword_init: true) do
      def initialize(**)
        super
        freeze
      end

      def to_s = "Index(#{object}, #{index})"
    end

    # メソッド呼出し `object.name(args)`(`push`/`set`。ADR 0017)と、ブロック付きの `object.each do |x| ... end`
    # (blockはDoBlockかnil。ADR 0021)。
    MethodCall = Struct.new(:object, :name, :arguments, :span, :block, keyword_init: true) do
      def initialize(object:, name:, arguments:, span:, block: nil)
        super
        freeze
      end

      def to_s = "MethodCall(#{[object, name, *arguments, block].compact.join(', ')})"
    end
  end
end
