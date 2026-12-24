# frozen_string_literal: true

module Luma
  module AST
    # 文字列リテラル。valueは復号済みの不変UTF-8文字列(ADR 0012)。
    Str = Struct.new(:value, :span, keyword_init: true) do
      def initialize(**)
        super
        freeze
      end

      def to_s = "Str(#{value.inspect})"
    end

    # 補間を含む文字列。partsはテキスト(Str)と補間式の並びで、ソース上の順(=評価順)。
    Interp = Struct.new(:parts, :span, keyword_init: true) do
      def initialize(**)
        super
        freeze
      end

      def to_s = "Interp(#{parts.join(', ')})"
    end
  end
end
