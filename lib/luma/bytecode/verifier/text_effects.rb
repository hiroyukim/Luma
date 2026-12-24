# frozen_string_literal: true

module Luma
  module Bytecode
    class Verifier
      # 文字列/Bytes命令の型検査(ADR 0012)。Effectsが使う。
      module TextEffects
        TEXT_SHAPES = {
          STR_BYTESIZE: %i[String Int], STR_SCALARS: %i[String Int],
          STR_TO_BYTES: %i[String Bytes], BYTES_SIZE: %i[Bytes Int],
          RES_OPEN: %i[String Int], RES_CLOSE: %i[Int Unit], # 資源の窓口(ADR 0020)
          BYTES_TO_ARRAY: %i[Bytes Array[Int]],
          HOST_WRITE: %i[String Unit], HOST_READ: %i[String Int], # 出力・テキスト読込みの窓口(ADR 0025)
          HOST_TAKE: %i[Int String], HOST_ERROR: %i[Int String]
        }.freeze
        OPCODES = (TEXT_SHAPES.keys + %i[TO_S CONCAT]).freeze

        private

        # 文字列/Bytes命令。CONCAT以外は引数1個・結果1個。TO_SはBytes以外の値(Int/Bool/Unit/String)を文字列にする。
        def text_op(index, instruction, stack)
          opcode = instruction.opcode
          return concat(index, instruction, stack) if opcode == :CONCAT

          operand = pop(index, stack, opcode)
          if opcode == :TO_S
            fail_at(index, "LUMA-V012", "TO_S cannot display #{operand}") unless Builtins::DISPLAYABLE.include?(operand)
            return stack.push(:String)
          end
          takes, gives = TEXT_SHAPES.fetch(opcode)
          expect(index, operand, takes, "operand of #{opcode}")
          stack.push(gives)
        end

        def concat(index, instruction, stack)
          instruction.operand.times { expect(index, pop(index, stack, :CONCAT), :String, "part of CONCAT") }
          stack.push(:String)
        end
      end
    end
  end
end
