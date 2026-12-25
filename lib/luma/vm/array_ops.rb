# frozen_string_literal: true

module Luma
  class VM
    # 配列命令(ADR 0017・0059)。VMが使う。オペランドは値スタックに残したまま処理し、最後に取り除く。
    module ArrayOps
      private

      # 配列命令(ADR 0017)。オペランドは値スタックに残したまま処理し、最後に取り除く。範囲外は命令のSpanでtrap。
      def array_op(program, ins, span)
        case ins.opcode
        when :NEW_ARRAY then new_array(ins.operand[1])
        when :INDEX_GET then index_get(span)
        when :ARRAY_PUSH then array_push
        when :ARRAY_LEN then push(@heap.fields(@stack.pop).length) # `each` の反復と `len`(ADR 0021・0059)
        when :ARRAY_POP then array_pop(program.enums[ins.operand])
        else array_set(span)
        end
      end

      def new_array(count)
        ref = @heap.allocate_array(@stack.last(count))
        @stack.pop(count)
        push(ref)
      end

      def index_get(span)
        array, position = @stack.last(2)
        element = @heap.fields(array).fetch(checked_position(array, position, span))
        @stack.pop(2)
        push(element)
      end

      def array_push
        array, value = @stack.last(2)
        @heap.array_push(array, value)
        @stack.pop(2)
        push(UNIT)
      end

      # 末尾を取り除いて Some で包む。空なら None(trapにしない。ADR 0058・0059)。取り除いた要素は、Someの割当て中に
      # 回収されないよう、いったん値スタックへ置いてルートにする。
      def array_pop(enum)
        elements = @heap.fields(@stack.last)
        return replace_top_with_enum(enum, "None", []) if elements.empty?

        @stack.push(@heap.array_pop(@stack.last))
        ref = @heap.allocate_enum(enum.name, "Some", [@stack.last])
        @stack.pop(2)
        push(ref)
      end

      def replace_top_with_enum(enum, variant, fields)
        ref = @heap.allocate_enum(enum.name, variant, fields)
        @stack.pop
        push(ref)
      end

      def array_set(span)
        array, position, value = @stack.last(3)
        @heap.array_set(array, checked_position(array, position, span), value)
        @stack.pop(3)
        push(UNIT)
      end

      def checked_position(array, position, span)
        length = @heap.fields(array).length
        raise Trap.index_out_of_range(span, position, length) unless position.between?(0, length - 1)

        position
      end
    end
  end
end
