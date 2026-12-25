# frozen_string_literal: true

module Luma
  module MIR
    class Printer
      # deferの登録と資源命令の表示(ADR 0048・0049)。Printerが使う。
      module DeferText
        private

        def arguments_text(instruction) = instruction.arguments.join(", ")

        # 例: `defer_push work$defer1#s7(v4, v5)`・`resource_op open v2`。
        def defer_text(instruction)
          case instruction
          when DeferPush then "defer_push #{instruction.name}##{instruction.callee}(#{arguments_text(instruction)})"
          when ResourceOp then "resource_op #{instruction.op} #{instruction.source}"
          else block_text(instruction)
          end
        end
      end
    end
  end
end
