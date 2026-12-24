# frozen_string_literal: true

module Luma
  module Bytecode
    class Verifier
      # 各命令がスタックとローカルに与える作用と、そのときの型検査。Flowが使う。
      module Effects
        ORDERING = %i[LT LE GT GE].freeze
        EQUALITY = %i[EQ NE].freeze
        TEXT_SHAPES = {
          STR_BYTESIZE: %i[String Int], STR_SCALARS: %i[String Int],
          STR_TO_BYTES: %i[String Bytes], BYTES_SIZE: %i[Bytes Int]
        }.freeze
        TEXT_OPCODES = (TEXT_SHAPES.keys + %i[TO_S CONCAT]).freeze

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
          when :RETURN, :HALT then check_final(index, opcode, stack)
          when :JUMP then nil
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
          opcode = instruction.opcode
          return text_op(index, instruction, stack) if TEXT_OPCODES.include?(opcode)

          right = pop(index, stack, opcode)
          return unary(index, right, stack) if opcode == :NEG

          left = pop(index, stack, opcode)
          if EQUALITY.include?(opcode)
            same = left == right && left != :Unit
            fail_at(index, "LUMA-V012", "#{opcode} compares #{left} with #{right}") unless same
          else
            expect(index, left, :Int, "left operand of #{opcode}")
            expect(index, right, :Int, "right operand of #{opcode}")
          end
          stack.push((ORDERING + EQUALITY).include?(opcode) ? :Bool : :Int)
        end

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
          if stack.empty?
            fail_at(index, opcode == :HALT ? "LUMA-V004" : "LUMA-V003", "#{opcode} needs a value, stack is empty")
          end
          unless stack.length == 1
            fail_at(index, "LUMA-V004", "#{opcode} expects exactly one value, got #{stack.length}")
          end
          return unless opcode == :RETURN

          expect(index, stack.first, @region.function.return_type, "return value of #{@region.function.name}")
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
