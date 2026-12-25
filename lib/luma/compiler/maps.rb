# frozen_string_literal: true

module Luma
  class Compiler
    # Map のコード生成(ADR 0058 決定2、ADR 0061)。Map型表は型ごとに1項目で、NEW_MAP が添字で参照する。
    # メソッドは対象・引数をソース順(=評価順)に積んでから、1命令を出す。
    module Maps
      METHOD_OPCODES = {
        "set" => :MAP_SET, "get" => :MAP_GET, "has" => :MAP_HAS, "remove" => :MAP_REMOVE, "len" => :MAP_LEN,
        "keys" => :MAP_KEYS
      }.freeze

      private

      def emit_map_new(typed) = emit(:NEW_MAP, map_type_index(typed.type), typed.node.span)

      # `get` の結果型 Option[V] は列挙型表の添字をオペランドにする(`pop` と同じ)。
      def emit_map_method(typed)
        node = typed.node
        operand = node.name == "get" ? @enum_types.index { |enum| enum.name.to_sym == typed.type } : nil
        emit(METHOD_OPCODES.fetch(node.name), operand, node.span)
      end

      def map_type_index(type)
        @map_types << type unless @map_types.include?(type)
        @map_types.index(type)
      end
    end
  end
end
