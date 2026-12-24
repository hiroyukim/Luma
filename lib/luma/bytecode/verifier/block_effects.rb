# frozen_string_literal: true

module Luma
  module Bytecode
    class Verifier
      # MAKE_BLOCK / CALL_BLOCK の型検査(ADR 0021)。Effectsが使う。
      module BlockEffects
        OPCODES = %i[MAKE_BLOCK CALL_BLOCK].freeze

        private

        def block_op(index, instruction, stack, locals)
          if instruction.opcode == :MAKE_BLOCK
            make_block(instruction.operand, stack)
          else
            call_block(index, instruction, stack, locals)
          end
        end

        # 閉包を積む。型はブロック型表から引く。
        def make_block(operand, stack) = stack.push(@program.block_types[operand[1]])

        # ローカルの閉包を呼ぶ。引数の個数と型は、そのローカルの関数型に一致すること。
        def call_block(index, instruction, stack, locals)
          slot, argc = instruction.operand
          type = locals[slot] || fail_at(index, "LUMA-V009", "local #{slot} may be read before it is assigned")
          unless Types.function?(type)
            fail_at(index, "LUMA-V012",
                    "CALL_BLOCK needs a function-typed local, got #{type}")
          end
          params = Types.function_params(type)
          if argc != params.length
            fail_at(index, "LUMA-V010",
                    "CALL_BLOCK argc #{argc} differs from the block's #{params.length} parameter(s)")
          end
          params.reverse_each { |param| expect(index, pop(index, stack, :CALL_BLOCK), param, "argument of the block") }
          stack.push(Types.function_return(type))
        end
      end
    end
  end
end
