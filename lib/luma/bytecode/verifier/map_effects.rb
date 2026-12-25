# frozen_string_literal: true

module Luma
  module Bytecode
    class Verifier
      # Map命令の型検査(ADR 0061)。Effectsが使う。Mapの型は、型表の項目(NEW_MAP)から積まれる。
      module MapEffects
        OPCODES = %i[NEW_MAP MAP_SET MAP_GET MAP_HAS MAP_REMOVE MAP_LEN MAP_KEYS].freeze

        private

        def map_op(index, instruction, stack)
          case instruction.opcode
          when :NEW_MAP then stack.push(@program.map_types[instruction.operand])
          when :MAP_SET then map_set(index, stack)
          when :MAP_GET then map_get(index, instruction.operand, stack)
          when :MAP_HAS, :MAP_REMOVE then map_lookup(index, instruction.opcode, stack, :Bool)
          when :MAP_LEN then map_operand(index, stack, :MAP_LEN).then { stack.push(:Int) }
          else stack.push(Types.array_of(Types.map_key(map_operand(index, stack, :MAP_KEYS))))
          end
        end

        def map_set(index, stack)
          value = pop(index, stack, :MAP_SET)
          key = pop(index, stack, :MAP_SET)
          map = map_operand(index, stack, :MAP_SET)
          expect(index, key, Types.map_key(map), "key of MAP_SET")
          expect(index, value, Types.map_value(map), "value of MAP_SET")
          stack.push(:Unit)
        end

        # キーを取り出して Bool を積む(has・remove)。
        def map_lookup(index, opcode, stack, result)
          key = pop(index, stack, opcode)
          map = map_operand(index, stack, opcode)
          expect(index, key, Types.map_key(map), "key of #{opcode}")
          stack.push(result)
        end

        # 値の型 V の `Option[V]`(変種は Some(V)・None の順)を積む。オペランドの列挙型表の項目が違えば拒否する。
        def map_get(index, operand, stack)
          key = pop(index, stack, :MAP_GET)
          map = map_operand(index, stack, :MAP_GET)
          expect(index, key, Types.map_key(map), "key of MAP_GET")
          value = Types.map_value(map)
          enum = @program.enums[operand]
          unless enum.name == "Option[#{value}]" && enum.variants == [["Some", [value]], ["None", []]]
            fail_at(index, "LUMA-V002", "MAP_GET operand #{operand} is not the enum Option[#{value}]")
          end
          stack.push(enum.name.to_sym)
        end

        # Map型の値を取り出す。Mapでなければ V012。
        def map_operand(index, stack, opcode)
          type = pop(index, stack, opcode)
          fail_at(index, "LUMA-V012", "operand of #{opcode} must be a Map, got #{type}") unless Types.map?(type)
          type
        end
      end
    end
  end
end
