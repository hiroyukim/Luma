# frozen_string_literal: true

module Luma
  class Compiler
    # 配列のコード生成(ADR 0017)。配列型表は型ごとに1項目で、NEW_ARRAY が添字で参照する。
    module Arrays
      METHOD_OPCODES = { "push" => :ARRAY_PUSH, "set" => :ARRAY_SET, "len" => :ARRAY_LEN, "pop" => :ARRAY_POP }.freeze

      private

      # 要素・対象・添字・引数をソース順(=評価順)に積んでから命令を出す。範囲の検査は命令が行う。
      def emit_array(typed)
        node = typed.node
        return emit_each(typed) if node.is_a?(AST::MethodCall) && node.block

        typed.children.each { |child| emit_node(child) }
        case node
        when AST::ArrayLit then emit(:NEW_ARRAY, [array_type_index(typed.type), typed.children.length], node.span)
        when AST::Index then emit(:INDEX_GET, nil, node.span)
        else emit_method(typed)
        end
      end

      def emit_method(typed)
        Types.map?(typed.children.first.type) ? emit_map_method(typed) : emit_array_method(typed)
      end

      # `pop` の結果型 Option[T] は列挙型表の添字をオペランドにする(ADR 0059)。ほかは対象と引数だけで足りる。
      def emit_array_method(typed)
        node = typed.node
        operand = node.name == "pop" ? @enum_types.index { |enum| enum.name.to_sym == typed.type } : nil
        emit(METHOD_OPCODES.fetch(node.name), operand, node.span)
      end

      def array_type_index(type)
        @array_types << type unless @array_types.include?(type)
        @array_types.index(type)
      end
    end
  end
end
