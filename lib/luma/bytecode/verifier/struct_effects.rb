# frozen_string_literal: true

module Luma
  module Bytecode
    class Verifier
      # 構造体命令の型検査(ADR 0013)。Effectsが使う。
      module StructEffects
        OPCODES = %i[NEW_STRUCT GET_FIELD].freeze

        private

        def struct_type?(type) = @program.structs.any? { |struct| struct.name.to_sym == type }

        def struct_op(index, instruction, stack)
          if instruction.opcode == :NEW_STRUCT
            new_struct(index, @program.structs[instruction.operand], stack)
          else
            get_field(index, instruction.operand, stack)
          end
        end

        # 宣言順のフィールド値(各型を検査)を取り出して構造体型を積む。
        def new_struct(index, struct, stack)
          if stack.length < struct.fields.length
            fail_at(index, "LUMA-V003", "stack underflow at NEW_STRUCT (#{struct.name} needs #{struct.fields.length})")
          end
          struct.fields.reverse_each do |name, type|
            expect(index, pop(index, stack, :NEW_STRUCT), type, "field '#{name}' of #{struct.name}")
          end
          stack.push(struct.name.to_sym)
        end

        # 構造体型の値から、そのフィールドの型を積む。
        def get_field(index, operand, stack)
          struct = @program.structs[operand[0]]
          expect(index, pop(index, stack, :GET_FIELD), struct.name.to_sym, "operand of GET_FIELD")
          stack.push(struct.fields[operand[1]][1])
        end
      end
    end
  end
end
