# frozen_string_literal: true

module Luma
  class VM
    # 文字列の連結(ADR 0012)と構造体命令(ADR 0013)。VMが使う。
    module ValueOps
      private

      # 積まれた順(左から右)のn個を連結する。
      def concat(count)
        push(Builtins.concat(@stack.pop(count)))
      end

      # 生成: 宣言順のフィールド値をn個取り出す。参照: 値のフィールドを、宣言順の添字で読む。
      def struct_op(program, ins)
        if ins.opcode == :NEW_STRUCT
          type = program.structs[ins.operand]
          push(StructValue.new(type.name, @stack.pop(type.fields.length)))
        else
          push(@stack.pop.fields.fetch(ins.operand[1]))
        end
      end
    end
  end
end
