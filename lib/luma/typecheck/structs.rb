# frozen_string_literal: true

module Luma
  class TypeChecker
    # 構造体の宣言・生成・フィールド参照の検査(ADR 0013)。構造体は公称型で、型名のシンボル(:User)で表す。
    module Structs
      # fieldsは宣言順の {フィールド名 => 型}。
      StructInfo = Struct.new(:fields)

      RESERVED_TYPE_NAMES = %w[Int Bool Unit String Bytes Never Array Map Fn Option Result].freeze
      RESERVED_FIELD_NAMES = ["new"].freeze

      private

      # 構造体名を先に全部登録するので、宣言順に関係なく前方参照できる。フィールドの型は後で解決する。
      # ジェネリックな構造体は雛形(@struct_templates)に置き、`Pair[Int, String]` が現れた時点で具体的な構造体(@structs の
      # 1項目。名前は型の記号 "Pair[Int,String]" と同じ)を作る。コード生成以降はジェネリクスを知らない(ADR 0130)。
      def register_struct_names(definitions)
        names = {}
        @struct_templates = {}
        definitions.each do |definition|
          if RESERVED_TYPE_NAMES.include?(definition.name) || names.key?(definition.name)
            fail_at("LUMA-T005", "struct '#{definition.name}' is already defined or is a built-in type name",
                    definition.span)
          end
          names[definition.name] = definition
          register_struct_template(definition)
        end
        @structs = names.reject { |name, _| @struct_templates.key?(name) }.transform_values { StructInfo.new({}) }
      end

      def resolve_struct_fields(definitions)
        definitions.each do |definition|
          next if @struct_templates.key?(definition.name)

          @structs.fetch(definition.name).fields.merge!(resolve_fields(definition.name, definition.fields))
        end
        @structs.each_value { |info| info.fields.freeze }
      end

      def resolve_fields(struct_name, field_decls)
        field_decls.each_with_object({}) do |field, fields|
          if fields.key?(field.name) || RESERVED_FIELD_NAMES.include?(field.name)
            fail_at("LUMA-T013", "field '#{field.name}' is duplicated or reserved in struct '#{struct_name}'",
                    field.span)
          end
          fields[field.name] = resolve_type(field.type)
        end
      end

      def check_struct_expr(node, expected = nil)
        case node
        when AST::StructNew then check_struct_new(node)
        when AST::FieldGet then check_field_get(node)
        else check_array_expr(node, expected)
        end
      end

      def check_struct_new(node)
        type = struct_new_type(node)
        info = @structs[type.to_s]
        check_init_names(node, info.fields.keys)
        values = node.inits.zip(info.fields.values).map do |init, field_type|
          expect_type(check_expr(init.value, field_type), field_type, "field '#{init.name}' of #{type}")
        end
        TypedNode.new(concrete_struct_new(node, type), type, values)
      end

      # 名前の検査は型検査より先。初期版はソース順=評価順を保つため、宣言順での指定を要求する(ADR 0013)。
      def check_init_names(node, declared)
        node.inits.each_with_index do |init, i|
          unless declared.include?(init.name)
            fail_at("LUMA-T014", "struct '#{node.name}' has no field '#{init.name}'", init.span)
          end
          if node.inits.first(i).any? { |earlier| earlier.name == init.name }
            fail_at("LUMA-T014", "field '#{init.name}' is given twice", init.span)
          end
        end
        check_missing_and_order(node, declared)
      end

      def check_missing_and_order(node, declared)
        missing = declared - node.inits.map(&:name)
        fail_at("LUMA-T014", "missing field(s): #{missing.join(', ')}", node.span) unless missing.empty?
        wrong = node.inits.zip(declared).find { |init, name| init.name != name }
        return unless wrong

        fail_at("LUMA-T014", "fields must be given in declaration order (#{declared.join(', ')})", wrong.first.span)
      end

      def check_field_get(node)
        object = check_expr(node.object)
        info = @structs[object.type.to_s]
        fail_at("LUMA-T001", "field access needs a struct value, got #{object.type}", node.object.span) unless info
        type = info.fields[node.name]
        fail_at("LUMA-T015", "struct '#{object.type}' has no field '#{node.name}'", node.span) unless type
        TypedNode.new(node, type, [object])
      end
    end
  end
end
