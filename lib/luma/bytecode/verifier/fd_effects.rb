# frozen_string_literal: true

module Luma
  module Bytecode
    class Verifier
      # fd操作・引数・取り出しの命令の型検査(ADR 0066)。Effectsが使う。オペランドは持たない(Structureが検査)。
      module FdEffects
        # opcode => [引数の型(積んだ順)、結果の型]。
        FD_SHAPES = {
          FD_OPEN: [%i[String Int], :Int],
          FD_READ: [%i[Int Int], :Int],
          FD_WRITE: [%i[Int Bytes], :Int],
          FD_CLOSE: [[:Int], :Int],
          HOST_ARGS: [[], :"Array[String]"],
          HOST_TAKE_ERROR: [[], :String],
          HOST_TAKE_BYTES: [[], :Bytes],
          HOST_EXIT: [[:Int], :Unit], # ADR 0073
          TERM_RAW: [%i[Int Int], :Int], # ADR 0107・0113
          TERM_SIZE: [[:Int], :Int],
          POLL: [%i[Int Int], :Int]
        }.freeze
        OPCODES = FD_SHAPES.keys.freeze

        private

        def fd_op(index, instruction, stack)
          opcode = instruction.opcode
          params, result = FD_SHAPES.fetch(opcode)
          check_depth(index, opcode, stack, params.length)
          params.reverse_each { |type| expect(index, pop(index, stack, opcode), type, "operand of #{opcode}") }
          stack.push(result)
        end
      end
    end
  end
end
