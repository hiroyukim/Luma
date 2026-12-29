# frozen_string_literal: true

module Luma
  class TypeChecker
    # ジェネリックな構造体 `struct Name[T]` の単相化(Issue #92、ADR 0130)。雛形(StructTemplate)に型引数を与えて、具体的な
    # 構造体(@structs の1項目。名前は型の記号 "Pair[Int,String]" と同じ)を作る。列挙型(Generics・Instantiation)と同じ方式で、
    # 上限(T022)・型パラメータの個数(T023)・型引数の個数(T024)も共有する。コード生成以降はジェネリクスを知らない。
    module GenericStructs
      # 雛形。fieldsはFieldDeclの列(型は型パラメータの名前を含みうるTypeRefのまま)。
      StructTemplate = Struct.new(:name, :params, :fields, :span)

      private

      def register_struct_template(definition)
        return if definition.params.empty?

        check_type_params(definition, "struct")
        @struct_templates[definition.name] = StructTemplate.new(definition.name, definition.params,
                                                                definition.fields, definition.span)
      end

      # 型の名前として宣言済みか(構造体・雛形・列挙型)。型パラメータ・インターフェースの名前の衝突検査が使う。
      def declared_type_name?(name)
        @structs.key?(name) || @struct_templates.key?(name) || @templates.key?(name)
      end

      # 具体的な構造体の表(型検査の結果として渡す): [[型名, [[フィールド名, 型], ...]], ...]。宣言順、続いて単相化した順。
      def struct_table = @structs.map { |name, info| [name, info.fields.to_a] }

      # 雛形に型引数を与えて、具体的な構造体を(まだ無ければ)作る。作る前に登録するので、自己参照(Option 経由)も解決できる。
      def instantiate_struct(template, args, span)
        type = Types.applied(template.name, args)
        return type if @validating || @structs.key?(type.to_s)

        check_instance_limit(template, span)
        info = Structs::StructInfo.new({})
        @structs[type.to_s] = info
        with_type_params(template.params.zip(args).to_h) do
          info.fields.merge!(resolve_fields(type.to_s, template.fields))
        end
        info.fields.freeze
        type
      end

      def resolve_applied_struct(template, type_ref)
        check_type_arg_count(template, type_ref.args.length, type_ref.span)
        instantiate_struct(template, type_ref.args.map { |arg| resolve_type(arg) }, type_ref.span)
      end

      def check_type_arg_count(template, count, span)
        return if count == template.params.length

        fail_at("LUMA-T024", "type '#{template.name}' takes #{template.params.length} type argument(s), got #{count}",
                span)
      end

      # 生成式の構造体の型。ジェネリックな構造体は型引数を明示した `Pair[Int, String].new(...)` だけ(推論しない。ADR 0130)。
      def struct_new_type(node)
        template = @struct_templates[node.name]
        if template
          check_type_arg_count(template, node.type_args.length, node.span)
          return instantiate_struct(template, node.type_args.map { |arg| resolve_type(arg) }, node.span)
        end
        plain_struct_type(node)
      end

      def plain_struct_type(node)
        fail_at("LUMA-T002", "undefined struct '#{node.name}'", node.span) unless @structs.key?(node.name)
        return node.name.to_sym if node.type_args.empty?

        fail_at("LUMA-T024", "type '#{node.name}' takes 0 type argument(s), got #{node.type_args.length}", node.span)
      end

      # 以降の工程は具体的な構造体の名前(`Pair[Int,String]`)で表を引く。ジェネリックなら名前を置き換えた新しい節点を返す。
      def concrete_struct_new(node, type)
        return node if type.to_s == node.name

        AST::StructNew.new(name: type.to_s, inits: node.inits, span: node.span)
      end
    end
  end
end
