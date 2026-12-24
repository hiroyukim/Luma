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
