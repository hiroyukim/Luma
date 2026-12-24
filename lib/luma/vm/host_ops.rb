# frozen_string_literal: true

module Luma
  class VM
    # Hostの状態を使う組込み命令(資源の開閉、ADR 0020)。VMが使う。
    module HostOps
      private

      # 引数を取り出してHostへ渡し、結果を積む。開いていないハンドルのcloseはtrap(LUMA-R005)。
      def resource_op(opcode, span)
        operand = @stack.last
        if opcode == :RES_OPEN
          result = @resources.open(@heap.string(operand))
        else
          raise Trap.invalid_resource(span, operand) unless @resources.open?(operand)

          @resources.close(operand)
          result = UNIT
        end
        @stack.pop
        push(result)
      end
    end
  end
end
