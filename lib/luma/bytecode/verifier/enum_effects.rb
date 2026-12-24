# frozen_string_literal: true

module Luma
  module Bytecode
    class Verifier
      # 列挙型命令の型検査(ADR 0018)。Effectsが使う。
      module EnumEffects
        OPCODES = %i[NEW_VARIANT IS_VARIANT GET_VARIANT_FIELD].freeze

        private

        def enum_type?(type) = @program.enums.any? { |enum| enum.name.to_sym == type }

        def enum_op(index, instruction, stack)
          enum = @program.enums[instruction.operand[0]]
          variant = enum.variants[instruction.operand[1]]
          case instruction.opcode
          when :NEW_VARIANT then new_variant(index, enum, variant, stack)
          when :IS_VARIANT
            expect(index, pop(index, stack, :IS_VARIANT), enum.name.to_sym, "operand of IS_VARIANT")
            stack.push(:Bool)
          else get_variant_field(index, enum, variant, instruction.operand[2], stack)
          end
        end

        # 引数の値(各型を検査)を宣言順に取り出して、列挙型の値を積む。
        def new_variant(index, enum, variant, stack)
          variant[1].reverse_each do |type|
            expect(index, pop(index, stack, :NEW_VARIANT), type, "argument of #{variant[0]} in #{enum.name}")
          end
          stack.push(enum.name.to_sym)
        end

        def get_variant_field(index, enum, variant, position, stack)
          expect(index, pop(index, stack, :GET_VARIANT_FIELD), enum.name.to_sym, "operand of GET_VARIANT_FIELD")
          stack.push(variant[1][position])
        end
      end
    end
  end
end
