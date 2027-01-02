# frozen_string_literal: true

module Luma
  class TypeChecker
    # 最小のジェネリクス(単相化)と標準preludeの列挙型(ADR 0016・0019)。ジェネリックな列挙型 `enum Name[T, U]` は
    # 型の雛形(Template)として持ち、`Name[Int, String]` が現れた時点で具体的な列挙型(@enums の1項目)を1つ作る。
    # 具体的な列挙型の名前は型の記号と同じ(:"Option[Int]")で、コード生成以降はジェネリクスを知らない。
    module Generics
      # 1つの宣言の型パラメータの上限(T023)と、単相化で作る具体的な型の総数の上限(T022)。
      MAX_PARAMS = 4
      MAX_INSTANCES = 128 # 32 から引上げ(ADR 0088 決定5。C1 自身が使うジェネリックな型の数が32を超えたため)

      # 雛形。variantsはVariantDeclの列(引数の型はTypeRefのまま。型パラメータの名前を含みうる)。
      Template = Struct.new(:name, :params, :variants, :span)
      # 具体的な列挙型。variantsは宣言順の {コンストラクタ名 => Ctor}。nameは具体的な型の名前、templateは雛形の名前。
      EnumInfo = Struct.new(:name, :template, :variants)
      # 具体的なコンストラクタ。enumは具体的な型の名前、typesは型パラメータを置き換え済みの引数の型。
      Ctor = Struct.new(:enum, :index, :name, :types)
      # コンストラクタ名の宣言。雛形名と宣言順の位置、引数の型(TypeRef)を持つ。
      CtorDecl = Struct.new(:template, :index, :name, :type_refs)

      def self.ref(name, *args) = AST::TypeRef.new(name: name, args: args, span: nil)
      def self.variant(name, *types) = AST::VariantDecl.new(name: name, types: types, span: nil)

      # 標準prelude(設計書3.4): `Option[T] = Some(T) | None`、`Result[T,E] = Ok(T) | Err(E)`。
      PRELUDE = [
        AST::EnumDef.new(name: "Option", params: ["T"], span: nil,
                         variants: [variant("Some", ref("T")), variant("None")]),
        AST::EnumDef.new(name: "Result", params: %w[T E], span: nil,
                         variants: [variant("Ok", ref("T")), variant("Err", ref("E"))])
      ].freeze
      PRELUDE_NAMES = PRELUDE.map(&:name).freeze

      private

      # 雛形とコンストラクタ名を登録する。ジェネリックでない列挙型も、型パラメータ0個の雛形として同じ道を通る。
      def register_templates(enum_defs, struct_defs)
        taken = struct_defs.map(&:name)
        @templates = {}
        @ctors = {}
        enum_defs.each do |definition|
          check_enum_name(definition, taken)
          check_type_params(definition)
          taken << definition.name
          @templates[definition.name] = Template.new(definition.name, definition.params, definition.variants,
                                                     definition.span)
          register_constructors(definition)
        end
      end

      def check_enum_name(definition, taken)
        return if PRELUDE.any? { |prelude| prelude.equal?(definition) }
        return unless Structs::RESERVED_TYPE_NAMES.include?(definition.name) || taken.include?(definition.name)

        fail_at("LUMA-T005", "enum '#{definition.name}' is already defined or is a built-in type name",
                definition.span)
      end

      def check_type_params(definition, kind = "enum")
        params = definition.params
        if params.length > MAX_PARAMS
          fail_at("LUMA-T023", "#{kind} '#{definition.name}' has #{params.length} type parameters; " \
                               "the limit is #{MAX_PARAMS}", definition.span)
        end
        duplicate = params.find { |name| params.count(name) > 1 }
        reserved = params.find { |name| Structs::RESERVED_TYPE_NAMES.include?(name) }
        return unless duplicate || reserved

        fail_at("LUMA-T005", "type parameter '#{duplicate || reserved}' of '#{definition.name}' is duplicated " \
                             "or is a built-in type name", definition.span)
      end

      def register_constructors(definition)
        definition.variants.each_with_index do |variant, index|
          if @ctors.key?(variant.name)
            fail_at("LUMA-T005", "constructor '#{variant.name}' is already defined", variant.span)
          end
          @ctors[variant.name] = CtorDecl.new(definition.name, index, variant.name, variant.types)
        end
      end

      # ジェネリックでない列挙型は宣言順に具体化する(列挙型表の並びが宣言順になる)。
      def instantiate_plain_enums
        @templates.each_value { |template| instantiate(template, [], template.span) if template.params.empty? }
      end

      # ジェネリックな雛形は、使われなくても宣言として検査する(未定義の型名など)。型パラメータは自分の名前の
      # 仮の型として扱い、具体的な型は作らない。
      def validate_generic_templates
        validate_struct_templates
        @templates.each_value do |template|
          next if template.params.empty?

          check_polymorphic_recursion(template)
          @validating = true
          with_type_params(template.params.to_h { |name| [name, name.to_sym] }) do
            template.variants.each { |variant| variant.types.each { |type| resolve_type(type) } }
          end
        ensure
          @validating = false
        end
      end

      # ジェネリックな構造体の雛形も同じく、使われなくてもフィールドの型を検査する(ADR 0130)。
      def validate_struct_templates
        @struct_templates.each_value do |template|
          @validating = true
          with_type_params(template.params.to_h { |name| [name, name.to_sym] }) do
            resolve_fields(template.name, template.fields)
          end
        ensure
          @validating = false
        end
      end

      # 多相再帰(自分自身を、自分の型パラメータそのままではない型引数で参照する)は初版で拒否する(T022)。
      def check_polymorphic_recursion(template)
        template.variants.each do |variant|
          variant.types.each do |type|
            each_type_ref(type) do |ref|
              next unless ref.name == template.name && ref.args.any? && ref.args.map(&:name) != template.params

              fail_at("LUMA-T022", "polymorphic recursion is not supported: '#{template.name}' refers to itself " \
                                   "with different type arguments", ref.span)
            end
          end
        end
      end

      def each_type_ref(ref, &block)
        yield ref
        ref.args.each { |arg| each_type_ref(arg, &block) }
      end
    end
  end
end
