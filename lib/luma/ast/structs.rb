# frozen_string_literal: true

module Luma
  module AST
    # 構造体の宣言 `struct Name ... end`(ADR 0013)。fieldsはFieldDeclの宣言順の列。
    StructDef = Struct.new(:name, :fields, :span, keyword_init: true) do
      def initialize(**)
        super
        freeze
      end

      def to_s = "StructDef(#{name}, [#{fields.join(', ')}])"
    end

    FieldDecl = Struct.new(:name, :type, :span, keyword_init: true) do
      def initialize(**)
        super
        freeze
      end

      def to_s = "FieldDecl(#{name}, #{type})"
    end

    # 生成式 `Name.new(field: expr, ...)`。initsはFieldInitのソース順(=評価順)の列。
    StructNew = Struct.new(:name, :inits, :span, keyword_init: true) do
      def initialize(**)
        super
        freeze
      end

      def to_s = "StructNew(#{[name, *inits].join(', ')})"
    end

    FieldInit = Struct.new(:name, :value, :span, keyword_init: true) do
      def initialize(**)
        super
        freeze
      end

      def to_s = "#{name}: #{value}"
    end

    # フィールド参照 `object.name`。読み出しだけで、代入構文は無い(フィールドは不変)。
    FieldGet = Struct.new(:object, :name, :span, keyword_init: true) do
      def initialize(**)
        super
        freeze
      end

      def to_s = "FieldGet(#{object}, #{name})"
    end
  end
end
