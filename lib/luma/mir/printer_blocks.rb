# frozen_string_literal: true

module Luma
  module MIR
    class Printer
      # doブロックの命令の表示(ADR 0052)。Printerが使う。
      module BlockText
        private

        # SSA形式でも、ブロックと共有するローカル(メモリに残るもの)は載せる。
        def locals_lines(function, ssa)
          return [locals_line(function)] unless ssa

          memory = function.locals.reject { |local| function.params.include?(local.symbol) }
          text = memory.map { |local| local_text(local.symbol, typed: true) }.join(", ")
          memory.empty? ? [] : ["  memory locals: #{text}"]
        end

        # 例: `make_block main$block1#s7`・`call_block v3(v4)`・`array_len v1`。
        def block_text(instruction)
          case instruction
          when MakeBlock then "make_block #{instruction.name}##{instruction.callee}"
          when CallBlock then "call_block #{instruction.closure}(#{instruction.arguments.join(', ')})"
          when ArrayLen then "array_len #{instruction.array}"
          end
        end
      end
    end
  end
end
