# frozen_string_literal: true

module Luma
  class VM
    # 文字列の連結(ADR 0012)と構造体命令(ADR 0013)。VMが使う。
    module ValueOps
      private

      # 文字列・Bytes定数は実行時にヒープへ割り当てる(定数表自体はRubyの値のまま)。
      def load_constant(value)
        value.is_a?(String) ? allocate_text(value) : value
      end

      # 割当てを伴う命令は、オペランドを値スタックに残したまま割り当てる(回収されない)。後で取り除く。
      def concat(count)
        parts = @stack.last(count).map { |ref| @heap.string(ref) }
        result = @heap.allocate_string(Builtins.concat(parts))
        @stack.pop(count)
        push(result)
      end

      # 引数1個の組込み命令。引数がObjRefなら中身へ戻して適用し、結果がString/Bytesならヒープへ割り当てる。
      def builtin(opcode)
        operand = @stack.last
        value = operand.is_a?(ObjRef) ? @heap.string(operand) : operand
        result = Builtins.apply(opcode, value)
        result = allocate_text(result) if result.is_a?(String)
        @stack.pop
        push(result)
      end

      def allocate_text(text)
        text.encoding == Encoding::BINARY ? @heap.allocate_bytes(text) : @heap.allocate_string(text)
      end

      def compound_op(program, ins, index)
        return struct_op(program, ins) if %i[NEW_STRUCT GET_FIELD].include?(ins.opcode)

        array_op(ins, program.spans[index])
      end

      # 配列命令(ADR 0017)。オペランドは値スタックに残したまま処理し、最後に取り除く。範囲外は命令のSpanでtrap。
      def array_op(ins, span)
        case ins.opcode
        when :NEW_ARRAY then new_array(ins.operand[1])
        when :INDEX_GET then index_get(span)
        when :ARRAY_PUSH then array_push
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

      # 生成: 宣言順のフィールド値をn個取り出す。参照: 値のフィールドを、宣言順の添字で読む。
      def struct_op(program, ins)
        if ins.opcode == :NEW_STRUCT
          type = program.structs[ins.operand]
          ref = @heap.allocate_struct(type.name, @stack.last(type.fields.length))
          @stack.pop(type.fields.length)
          push(ref)
        else
          push(@heap.fields(@stack.pop).fetch(ins.operand[1]))
        end
      end
    end
  end
end
