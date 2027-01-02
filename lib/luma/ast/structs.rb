# frozen_string_literal: true

module Luma
  module AST
    # 構造体の宣言 `struct Name ... end`(ADR 0013)。fieldsはFieldDeclの宣言順の列。
    # paramsは型パラメータ名の列(`struct Pair[A, B]` なら ["A", "B"]。ジェネリックでなければ空。ADR 0130)。
    StructDef = Struct.new(:name, :fields, :span, :params, keyword_init: true) do
      def initialize(name:, fields:, span:, params: [])
        super(name: name, fields: fields, span: span, params: params.freeze)
        freeze
      end

      def to_s = "StructDef(#{[name, *params].join(', ')}, [#{fields.join(', ')}])"
    end

    FieldDecl = Struct.new(:name, :type, :span, keyword_init: true) do
      def initialize(**)
        super
        freeze
      end

      def to_s = "FieldDecl(#{name}, #{type})"
    end

    # 生成式 `Name.new(field: expr, ...)`。initsはFieldInitのソース順(=評価順)の列。
    # type_argsはジェネリックな構造体の型引数(`Pair[Int, String].new(...)` なら TypeRef 2個。そうでなければ空。ADR 0130)。
    StructNew = Struct.new(:name, :inits, :span, :type_args, keyword_init: true) do
      def initialize(name:, inits:, span:, type_args: [])
        super(name: name, inits: inits, span: span, type_args: type_args.freeze)
        freeze
      end

      def to_s = "StructNew(#{[name, *type_args, *inits].join(', ')})"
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
