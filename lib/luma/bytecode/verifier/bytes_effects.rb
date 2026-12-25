# frozen_string_literal: true

module Luma
  module Bytecode
    class Verifier
      # Bytes と String の組込み命令の型検査(ADR 0057 決定1、ADR 0062)。Effectsが使う。
      module BytesEffects
        # opcode => [引数の型(積んだ順)、結果の型]。STR_FROM_BYTES の結果は列挙型表のオペランドで決まる。
        BYTES_SHAPES = {
          BYTES_GET: [%i[Bytes Int], :Int],
          BYTES_SLICE: [%i[Bytes Int Int], :Bytes],
          BYTES_CONCAT: [%i[Bytes Bytes], :Bytes],
          BYTES_FROM_ARRAY: [[:"Array[Int]"], :Bytes],
          STR_FROM_BYTES: [[:Bytes], nil]
        }.freeze
        OPCODES = BYTES_SHAPES.keys.freeze

        private

        def bytes_op(index, instruction, stack)
          opcode = instruction.opcode
          params, result = BYTES_SHAPES.fetch(opcode)
          check_depth(index, opcode, stack, params.length)
          params.reverse_each { |type| expect(index, pop(index, stack, opcode), type, "operand of #{opcode}") }
          stack.push(result || option_of_string(index, instruction.operand))
        end

        def check_depth(index, opcode, stack, needed)
          return if stack.length >= needed

          fail_at(index, "LUMA-V003", "stack underflow at #{opcode} (needs #{needed})")
        end

        # オペランドの列挙型表の項目が `Option[String]`(変種は Some(String)・None の順)でなければ拒否する。
        def option_of_string(index, operand)
          enum = @program.enums[operand]
          unless enum && enum.name == "Option[String]" && enum.variants == [["Some", [:String]], ["None", []]]
            fail_at(index, "LUMA-V002", "STR_FROM_BYTES operand #{operand} is not the enum Option[String]")
          end
          enum.name.to_sym
        end
      end
    end
  end
end
