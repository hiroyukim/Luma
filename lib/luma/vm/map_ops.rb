# frozen_string_literal: true

module Luma
  class VM
    # Map命令(ADR 0058 決定2、ADR 0061)。VMが使う。オペランドは値スタックに残したまま処理し、最後に取り除くので、
    # 割当て(Option・keys の配列)の途中で回収されない。キーの文字列がマップからだけ参照されていても、
    # ヒープのマークがマップの中身を辿る。
    module MapOps
      OPCODES = %i[NEW_MAP MAP_SET MAP_GET MAP_HAS MAP_REMOVE MAP_LEN MAP_KEYS].freeze

      private

      def map_op(program, ins)
        case ins.opcode
        when :NEW_MAP then push(@heap.allocate_map)
        when :MAP_SET then map_set
        when :MAP_GET then map_get(program.enums[ins.operand])
        when :MAP_HAS then replace_top(2, @heap.map_has?(*@stack.last(2)))
        when :MAP_REMOVE then replace_top(2, !@heap.map_remove(*@stack.last(2)).nil?)
        when :MAP_LEN then replace_top(1, @heap.map_length(@stack.last))
        else map_keys
        end
      end

      def replace_top(count, value)
        @stack.pop(count)
        push(value)
      end

      def map_set
        map, key, value = @stack.last(3)
        @heap.map_set(map, key, value)
        replace_top(3, UNIT)
      end

      # 無ければ None(trapにしない)、あれば Some(値)。
      def map_get(enum)
        map, key = @stack.last(2)
        entry = @heap.map_get(map, key)
        variant, fields = entry ? ["Some", [entry.last]] : ["None", []]
        result = @heap.allocate_enum(enum.name, variant, fields)
        replace_top(2, result)
      end

      def map_keys
        ref = @heap.allocate_array(@heap.map_keys(@stack.last))
        replace_top(1, ref)
      end
    end
  end
end
