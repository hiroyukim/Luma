# frozen_string_literal: true

module Luma
  # 不変AST。各ノードはSpanを持ち、変換が必要なら新しいノードを返す。
  # ノード名は設計書3.5節の表記(Int/Add/Mul...)に合わせる。単項+のPosは暫定(ADR 0002)。
  module AST
    # トップレベルの項目列。M1〜M3の単一式プログラムは項目1個の式、M4以降はDefの列(ADR 0009)。
    Program = Struct.new(:items, :span, keyword_init: true) do
      def initialize(**)
        super
        freeze
      end

      # 単一式プログラム向けの互換アクセサ(評価器・コンパイラが使う)。
      def expression = items.first

      def to_s = "Program(#{items.join(', ')})"
    end

    Int = Struct.new(:value, :span, keyword_init: true) do
      def initialize(**)
        super
        freeze
      end

      def to_s = "Int(#{value})"
    end

    # 単項演算。operandは式ノード。
    class Unary < Struct.new(:operand, :span, keyword_init: true) # rubocop:disable Style/StructInheritance
      def initialize(**)
        super
        freeze
      end

      def to_s = "#{self.class.name.split('::').last}(#{operand})"
    end

    class Neg < Unary; end
    class Pos < Unary; end

    # 二項演算。左結合の木はParserが組み立てる。
    class Binary < Struct.new(:left, :right, :span, keyword_init: true) # rubocop:disable Style/StructInheritance
      def initialize(**)
        super
        freeze
      end

      def to_s = "#{self.class.name.split('::').last}(#{left}, #{right})"
    end

    class Add < Binary; end
    class Sub < Binary; end
    class Mul < Binary; end
    class Div < Binary; end
    class Rem < Binary; end
  end
end

require_relative "ast/syntax"
require_relative "ast/text"
require_relative "ast/structs"
require_relative "ast/arrays"
require_relative "ast/enums"
require_relative "ast/defer"
require_relative "ast/blocks"
require_relative "ast/modules"
require_relative "ast/interfaces"
