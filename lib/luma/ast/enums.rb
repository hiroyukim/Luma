# frozen_string_literal: true

module Luma
  module AST
    # 列挙型の宣言 `enum Name ... end`(ADR 0018)。variantsはVariantDeclの宣言順の列。
    # paramsは型パラメータ名の列(`enum Option[T]` なら ["T"]。ジェネリックでなければ空。ADR 0019)。
    EnumDef = Struct.new(:name, :variants, :span, :params, keyword_init: true) do
      def initialize(name:, variants:, span:, params: [])
        super(name: name, variants: variants, span: span, params: params.freeze)
        freeze
      end

      def to_s = "EnumDef(#{[name, *params].join(', ')}, [#{variants.join(', ')}])"
    end

    # コンストラクタ(変種)の宣言。typesは引数の型(TypeRef)の列で、引数なしは空。
    VariantDecl = Struct.new(:name, :types, :span, keyword_init: true) do
      def initialize(**)
        super
        freeze
      end

      def to_s = "VariantDecl(#{[name, *types].join(', ')})"
    end

    # `case subject / in pattern / ... / else / end`。armsはCaseArmのソース順の列。式として値を持つ。
    Case = Struct.new(:subject, :arms, :span, keyword_init: true) do
      def initialize(**)
        super
        freeze
      end

      def to_s = "Case(#{[subject, *arms].join(', ')})"
    end

    # 1本の腕。patternがnilなら `else` の腕。
    CaseArm = Struct.new(:pattern, :body, :span, keyword_init: true) do
      def initialize(**)
        super
        freeze
      end

      def to_s = "CaseArm(#{[pattern || 'else', body].join(', ')})"
    end

    # パターン `Name(a, b)`。構造はコンストラクタ名と、その直下の名前または `_` まで(ADR 0016)。
    Pattern = Struct.new(:name, :bindings, :span, keyword_init: true) do
      def initialize(**)
        super
        freeze
      end

      def to_s = "Pattern(#{[name, *bindings].join(', ')})"
    end

    # パターンの引数の名前。`_` は値を捨てる。
    Binding = Struct.new(:name, :span, keyword_init: true) do
      def initialize(**)
        super
        freeze
      end

      def to_s = "Binding(#{name})"
    end

    # `try(operand)`。組込み構文で、通常の関数呼出しではない(設計書3.6、ADR 0019)。
    Try = Struct.new(:operand, :span, keyword_init: true) do
      def initialize(**)
        super
        freeze
      end

      def to_s = "Try(#{operand})"
    end
  end
end
