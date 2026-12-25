# frozen_string_literal: true

module Luma
  class VM
    # Bytes と String の組込み命令(ADR 0057 決定1、ADR 0062)。VMが使う。オペランドは値スタックに残したまま
    # 割り当て、最後に取り除くので、割当て(結果のBytes・String・Option)の途中で回収されない(--gc-stress のテストあり)。
    module BytesOps
      ARITY = { BYTES_GET: 2, BYTES_SLICE: 3, BYTES_CONCAT: 2, BYTES_FROM_ARRAY: 1, STR_FROM_BYTES: 1 }.freeze

      private

      def bytes_op(program, ins, span)
        count = ARITY.fetch(ins.opcode)
        args = @stack.last(count).map { |operand| bytes_argument(operand) }
        result = Builtins::ByteFunctions.apply(ins.opcode, args, span)
        return utf8_result(program.enums[ins.operand], result, count) if ins.opcode == :STR_FROM_BYTES

        result = @heap.allocate_bytes(result) if result.is_a?(String)
        @stack.pop(count)
        push(result)
      end

      # Bytes は中身の文字列へ、Array[Int] は要素(Int)の配列へ戻す。Int(位置・長さ)はそのまま。
      def bytes_argument(operand)
        return operand unless operand.is_a?(ObjRef)

        @heap.fetch(operand).kind == :array ? @heap.fields(operand) : @heap.string(operand)
      end

      # 正しければ Some(String)、そうでなければ None(trapにしない)。Stringは Some の割当て中に回収されないよう、
      # いったん値スタックへ置いてルートにする(`ARRAY_POP` と同じ)。
      def utf8_result(enum, text, count)
        if text.nil?
          ref = @heap.allocate_enum(enum.name, "None", [])
        else
          @stack.push(@heap.allocate_string(text))
          ref = @heap.allocate_enum(enum.name, "Some", [@stack.last])
          @stack.pop
        end
        @stack.pop(count)
        push(ref)
      end
    end
  end
end
