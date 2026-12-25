# frozen_string_literal: true

module Luma
  module MIR
    # 命令・終端が読む値(ValueId)の置き換え。SSA構築と最適化が、値の置換(コピー伝播など)に使う。
    # MIRは不変なので、新しいノードを返す。置換表に無い値はそのまま。
    module Operands
      module_function

      def replace(node, map)
        return node if map.empty?

        case node
        when StoreLocal, Unary, ToS, StrMeasure, ResourceOp then node.with(source: node_source(node, map))
        when Binary then node.with(left: map.fetch(node.left, node.left), right: map.fetch(node.right, node.right))
        when Call, DeferPush then node.with(arguments: node.arguments.map { |value| map.fetch(value, value) }.freeze)
        when CallBlock then replace_call_block(node, map)
        else replace_lists(node, map)
        end
      end

      def replace_call_block(node, map)
        node.with(closure: map.fetch(node.closure, node.closure),
                  arguments: node.arguments.map { |value| map.fetch(value, value) }.freeze)
      end

      def replace_lists(node, map)
        case node
        when Concat, NewArray, NewStruct, NewVariant then replace_list(node, map)
        when ArrayGet, ArrayPush, ArraySet, ArrayLen, FieldGet, IsVariant, VariantField then replace_array_operands(
          node, map
        )
        when Phi then node.with(sources: node.sources.transform_values { |value| map.fetch(value, value) })
        else replace_terminator(node, map)
        end
      end

      # 値の列を持つ命令(Concatの部分・NewArrayの要素・NewStruct・NewVariantのフィールド)。列のフィールド名は命令ごとに違う。
      LIST_FIELDS = { Concat => :parts, NewArray => :elements, NewStruct => :fields, NewVariant => :fields }.freeze

      def replace_list(node, map)
        field = LIST_FIELDS.fetch(node.class)
        node.with(field => node.public_send(field).map { |value| map.fetch(value, value) }.freeze)
      end

      # 配列・構造体の読み出し命令の、値を読むフィールド(array・index・value・object)のうち、その命令が持つものだけを置き換える。
      def replace_array_operands(node, map)
        fields = %i[array index value object].select { |field| node.respond_to?(field) }
        node.with(**fields.to_h { |field| [field, map.fetch(node.public_send(field), node.public_send(field))] })
      end

      def replace_terminator(node, map)
        case node
        when Branch then node.with(condition: map.fetch(node.condition, node.condition))
        when Return then node.with(value: map.fetch(node.value, node.value))
        else node
        end
      end

      def node_source(node, map) = map.fetch(node.source, node.source)

      def replace_in(function, map)
        return function if map.empty?

        blocks = function.blocks.map do |block|
          Block.new(id: block.id, instructions: block.instructions.map { |i| replace(i, map) },
                    terminator: replace(block.terminator, map))
        end
        function.with(blocks: blocks)
      end

      # 値の別名の連鎖(a→b、b→c)をたどって、最後の値にそろえた表を返す。
      def resolve(map)
        map.transform_values do |value|
          value = map.fetch(value) while map.key?(value)
          value
        end
      end
    end
  end
end
