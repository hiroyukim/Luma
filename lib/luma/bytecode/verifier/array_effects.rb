# frozen_string_literal: true

module Luma
  module Bytecode
    class Verifier
      # 配列命令の型検査(ADR 0017)。Effectsが使う。
      module ArrayEffects
        OPCODES = %i[NEW_ARRAY INDEX_GET ARRAY_PUSH ARRAY_SET ARRAY_LEN ARRAY_POP].freeze

        private

        def array_op(index, instruction, stack)
          case instruction.opcode
          when :NEW_ARRAY then new_array(index, instruction.operand, stack)
          when :INDEX_GET then index_get(index, stack)
          when :ARRAY_LEN then array_len(index, stack)
          when :ARRAY_POP then array_pop(index, instruction.operand, stack)
          when :ARRAY_PUSH then array_push(index, stack)
          else array_set(index, stack)
          end
        end

        # 表の型の要素型で、n個の値を検査して配列型を積む。
        def new_array(index, operand, stack)
          type = @program.array_types[operand[0]]
          fail_at(index, "LUMA-V003", "stack underflow at NEW_ARRAY (needs #{operand[1]})") if stack.length < operand[1]
          operand[1].times { expect(index, pop(index, stack, :NEW_ARRAY), Types.element(type), "element of #{type}") }
          stack.push(type)
        end

        # 配列の長さ(Int)。`each` の反復が使う(ADR 0021)。
        def array_len(index, stack)
          array_operand(index, stack, :ARRAY_LEN)
          stack.push(:Int)
        end

        # 配列を取り出して、その要素型の Option を積む(ADR 0059)。オペランドの列挙型表の項目が、
        # 要素型 T の `Option[T]`(変種は Some(T)・None の順)でなければ拒否する。
        def array_pop(index, operand, stack)
          type = array_operand(index, stack, :ARRAY_POP)
          enum = @program.enums[operand]
          expected = [["Some", [Types.element(type)]], ["None", []]]
          unless enum.name == "Option[#{Types.element(type)}]" && enum.variants == expected
            fail_at(index, "LUMA-V002", "ARRAY_POP operand #{operand} is not the enum Option[#{Types.element(type)}]")
          end
          stack.push(enum.name.to_sym)
        end

        def index_get(index, stack)
          expect(index, pop(index, stack, :INDEX_GET), :Int, "index of INDEX_GET")
          stack.push(Types.element(array_operand(index, stack, :INDEX_GET)))
        end

        def array_push(index, stack)
          value = pop(index, stack, :ARRAY_PUSH)
          expect(index, value, Types.element(array_operand(index, stack, :ARRAY_PUSH)), "value of ARRAY_PUSH")
          stack.push(:Unit)
        end

        def array_set(index, stack)
          value = pop(index, stack, :ARRAY_SET)
          expect(index, pop(index, stack, :ARRAY_SET), :Int, "index of ARRAY_SET")
          expect(index, value, Types.element(array_operand(index, stack, :ARRAY_SET)), "value of ARRAY_SET")
          stack.push(:Unit)
        end

        # 配列型の値を取り出す。配列でなければV012。
        def array_operand(index, stack, opcode)
          type = pop(index, stack, opcode)
          fail_at(index, "LUMA-V012", "operand of #{opcode} must be an Array, got #{type}") unless Types.array?(type)
          type
        end
      end
    end
  end
end
