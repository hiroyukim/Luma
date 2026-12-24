# frozen_string_literal: true

require_relative "struct_effects"
require_relative "text_effects"
require_relative "array_effects"
require_relative "enum_effects"

module Luma
  module Bytecode
    class Verifier
      # 各命令がスタックとローカルに与える作用と、そのときの型検査。Flowが使う。
      module Effects
        include StructEffects
        include TextEffects
        include ArrayEffects
        include EnumEffects

        ORDERING = %i[LT LE GT GE].freeze
        EQUALITY = %i[EQ NE].freeze

        private

        def apply(index, instruction, stack, locals)
          opcode = instruction.opcode
          case opcode
          when :CONST then stack.push(constant_type(index, instruction))
          when :LOAD_LOCAL then stack.push(local_type(index, instruction, locals))
          when :STORE_LOCAL then locals[instruction.operand] = pop(index, stack, opcode)
          when :POP then pop(index, stack, opcode)
          when :JUMP_IF_FALSE then expect(index, pop(index, stack, opcode), :Bool, "branch condition")
          when :CALL then call(index, instruction, stack)
          when :RETURN, :RETURN_UNWIND, :HALT then check_final(index, opcode, stack)
          when :JUMP, :DEFER, :DEFER_END then nil
          else operate(index, instruction, stack)
          end
        end

        def constant_type(index, instruction)
          value = @program.constants[instruction.operand]
          case value
          when Integer then :Int
          when true, false then :Bool
          when UNIT then :Unit
          when String then string_constant_type(index, instruction, value)
          else fail_at(index, "LUMA-V002", "constant #{instruction.operand} has an unsupported value #{value.inspect}")
          end
        end

        # 文字列定数はUTF-8として正しいものだけ(BytesはBINARY。定数にはできない)。
        def string_constant_type(index, instruction, value)
          return :String if value.encoding == Encoding::UTF_8 && value.valid_encoding?

          fail_at(index, "LUMA-V002", "constant #{instruction.operand} is not valid UTF-8 text")
        end

        def local_type(index, instruction, locals)
          locals[instruction.operand] ||
            fail_at(index, "LUMA-V009", "local #{instruction.operand} may be read before it is assigned")
        end

        def operate(index, instruction, stack)
          case instruction.opcode
          when *TextEffects::OPCODES then text_op(index, instruction, stack)
          when *StructEffects::OPCODES then struct_op(index, instruction, stack)
          when *ArrayEffects::OPCODES then array_op(index, instruction, stack)
          when *EnumEffects::OPCODES then enum_op(index, instruction, stack)
          else arithmetic(index, instruction.opcode, stack)
          end
        end

        def arithmetic(index, opcode, stack)
          right = pop(index, stack, opcode)
          return unary(index, right, stack) if opcode == :NEG

          left = pop(index, stack, opcode)
          if EQUALITY.include?(opcode)
            fail_at(index, "LUMA-V012", "#{opcode} compares #{left} with #{right}") unless comparable?(left, right)
          else
            expect(index, left, :Int, "left operand of #{opcode}")
            expect(index, right, :Int, "right operand of #{opcode}")
          end
          stack.push((ORDERING + EQUALITY).include?(opcode) ? :Bool : :Int)
        end

        # Unit・構造体・配列・列挙型は比較できない(ADR 0013・0017・0018)。
        def comparable?(left, right)
          left == right && left != :Unit && !struct_type?(left) && !Types.array?(left) && !enum_type?(left)
        end

        def unary(index, operand, stack)
          expect(index, operand, :Int, "operand of NEG")
          stack.push(:Int)
        end

        def call(index, instruction, stack)
          function = @program.functions[instruction.operand[0]]
          function.params.reverse_each do |type|
            expect(index, pop(index, stack, :CALL), type, "argument of #{function.name}")
          end
          stack.push(function.return_type)
        end

        # RETURN/HALTの時点で値スタックにちょうど1個(関数ならその型が戻り型)。
        def check_final(index, opcode, stack)
          return check_unwind(index, stack) if opcode == :RETURN_UNWIND

          if stack.empty?
            fail_at(index, opcode == :HALT ? "LUMA-V004" : "LUMA-V003", "#{opcode} needs a value, stack is empty")
          end
          unless stack.length == 1
            fail_at(index, "LUMA-V004", "#{opcode} expects exactly one value, got #{stack.length}")
          end
          return unless opcode == :RETURN

          expect(index, stack.first, @region.function.return_type, "return value of #{@region.function.name}")
        end

        # RETURN_UNWIND(ADR 0019): 先頭の値を戻り値にして関数から戻り、その下に残った値は捨てる。
        # 式の途中で値が積まれている位置からの早期return(try)に使う。先頭の型が戻り型であること。
        def check_unwind(index, stack)
          fail_at(index, "LUMA-V003", "RETURN_UNWIND needs a value, stack is empty") if stack.empty?
          expect(index, stack.last, @region.function.return_type, "return value of #{@region.function.name}")
        end

        def pop(index, stack, opcode)
          return stack.pop unless stack.empty?

          fail_at(index, "LUMA-V003", "stack underflow at #{opcode}")
        end

        def expect(index, actual, expected, what)
          return if actual == expected

          fail_at(index, "LUMA-V012", "#{what} must be #{expected}, got #{actual}")
        end
      end
    end
  end
end
