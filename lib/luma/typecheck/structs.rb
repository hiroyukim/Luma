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
      def register_struct_names(definitions)
        names = {}
        definitions.each do |definition|
          if RESERVED_TYPE_NAMES.include?(definition.name) || names.key?(definition.name)
            fail_at("LUMA-T005", "struct '#{definition.name}' is already defined or is a built-in type name",
                    definition.span)
          end
          names[definition.name] = definition
        end
        @structs = names.transform_values { StructInfo.new({}) }
      end

      def resolve_struct_fields(definitions)
        definitions.each { |definition| @structs.fetch(definition.name).fields.merge!(resolve_fields(definition)) }
        @structs.each_value { |info| info.fields.freeze }
      end

      def resolve_fields(definition)
        definition.fields.each_with_object({}) do |field, fields|
          if fields.key?(field.name) || RESERVED_FIELD_NAMES.include?(field.name)
            fail_at("LUMA-T013", "field '#{field.name}' is duplicated or reserved in struct '#{definition.name}'",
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
        info = @structs[node.name]
        fail_at("LUMA-T002", "undefined struct '#{node.name}'", node.span) unless info
        check_init_names(node, info.fields.keys)
        values = node.inits.zip(info.fields.values).map do |init, type|
          expect_type(check_expr(init.value, type), type, "field '#{init.name}' of #{node.name}")
        end
        TypedNode.new(node, node.name.to_sym, values)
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
