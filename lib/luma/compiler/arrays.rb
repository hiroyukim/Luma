# frozen_string_literal: true

module Luma
  class Compiler
    # 配列のコード生成(ADR 0017)。配列型表は型ごとに1項目で、NEW_ARRAY が添字で参照する。
    module Arrays
      METHOD_OPCODES = { "push" => :ARRAY_PUSH, "set" => :ARRAY_SET }.freeze

      private

      # 要素・対象・添字・引数をソース順(=評価順)に積んでから命令を出す。範囲の検査は命令が行う。
      def emit_array(typed)
        node = typed.node
        return emit_each(typed) if node.is_a?(AST::MethodCall) && node.block

        typed.children.each { |child| emit_node(child) }
        case node
        when AST::ArrayLit then emit(:NEW_ARRAY, [array_type_index(typed.type), typed.children.length], node.span)
        when AST::Index then emit(:INDEX_GET, nil, node.span)
        else emit(METHOD_OPCODES.fetch(node.name), nil, node.span)
        end
      end

      def array_type_index(type)
        @array_types << type unless @array_types.include?(type)
        @array_types.index(type)
      end
    end
  end
end
