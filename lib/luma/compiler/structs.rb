# frozen_string_literal: true

module Luma
  class Compiler
    # 構造体表の作成と、生成・フィールド参照のコード生成(ADR 0013)。
    module Structs
      private

      def struct_type(definition)
        fields = definition.fields.map { |f| [f.name, TypeChecker.type_symbol(f.type.name)] }
        Bytecode::StructType.new(name: definition.name, fields: fields)
      end

      def struct_index(name) = @struct_types.index { |t| t.name == name }

      # 生成: 初期値をソース順(=宣言順。検査済み)に積んでから NEW_STRUCT。参照: 対象を積んでから GET_FIELD。
      def emit_struct(typed)
        node = typed.node
        typed.children.each { |child| emit_node(child) }
        if node.is_a?(AST::StructNew)
          emit(:NEW_STRUCT, struct_index(node.name), node.span)
        else
          index = struct_index(typed.children.first.type.to_s)
          field = @struct_types[index].fields.index { |name, _| name == node.name }
          emit(:GET_FIELD, [index, field], node.span)
        end
      end
    end
  end
end
