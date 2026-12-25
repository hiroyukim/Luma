# frozen_string_literal: true

require_relative "verifier_arrays"
require_relative "verifier_structs"
require_relative "verifier_enums"

module Luma
  module MIR
    class Verifier
      # 参照と型の検査(M007・M008)。Verifierが使う。配列命令の検査は ArrayChecks(ADR 0033)。
      module TypeChecks
        include ArrayChecks
        include StructChecks
        include EnumChecks

        private

        def check_types(block)
          block.instructions.each { |instruction| check_instruction(block, instruction) }
          check_terminator_types(block)
        end

        def check_instruction(block, instruction)
          case instruction
          when LoadLocal then local_of(block, instruction, instruction.local)
          when StoreLocal then check_store(block, instruction)
          when Call then check_call(block, instruction)
          when Phi then check_phi_types(block, instruction)
          when Param then check_param(block, instruction)
          else check_heap_types(block, instruction)
          end
        end

        # Ref型と即値型の取り違え(M013、ADR 0030)。値の型の不一致(代入・引数・phi・returnなど)は従来どおりM008。
        def check_heap_types(block, instruction)
          case instruction
          when Const then expect_immediate(block, instruction, instruction.type, "const")
          when Unary, Binary then check_operands_immediate(block, instruction)
          when NewString then expect_string(block, instruction, instruction.type, "new_string result")
          when Concat then check_concat(block, instruction)
          when ToS then expect_string(block, instruction, instruction.type, "to_s result")
          when StrMeasure then check_str_measure(block, instruction)
          else check_array_types(block, instruction)
          end
        end

        def check_operands_immediate(block, instruction)
          instruction.used.each { |value| expect_immediate(block, instruction, @value_types.fetch(value), "operand") }
        end

        def check_concat(block, instruction)
          expect_string(block, instruction, instruction.type, "concat result")
          instruction.parts.each { |part| expect_string(block, instruction, @value_types.fetch(part), "concat part") }
        end

        def check_str_measure(block, instruction)
          expect_string(block, instruction, @value_types.fetch(instruction.source), "str_measure source")
          return if instruction.type == @types.id_of(:Int)

          fail_block(block, "LUMA-M013", "str_measure result has type #{@types.display_name(instruction.type)}, " \
                                         "expected Int", instruction)
        end

        def expect_immediate(block, instruction, type, what)
          return unless @types.heap_ref?(type)

          fail_block(block, "LUMA-M013", "#{what} has heap reference type #{@types.display_name(type)}, " \
                                         "expected an immediate type", instruction)
        end

        def expect_string(block, instruction, type, what)
          return if type == @types.id_of(:String)

          fail_block(block, "LUMA-M013", "#{what} has type #{@types.display_name(type)}, expected Ref[String]",
                     instruction)
        end

        def check_phi_types(block, phi)
          phi.sources.each_value { |value| expect_type(block, phi, @value_types.fetch(value), phi.type, "phi input") }
        end

        def check_param(block, param)
          unless @function.params.include?(param.local)
            fail_block(block, "LUMA-M007", "#{param.local} is not a parameter of #{@function.name}", param)
          end
          expect_type(block, param, param.type, local_of(block, param, param.local).type, "parameter")
        end

        def local_of(block, instruction, symbol)
          @locals[symbol] || fail_block(block, "LUMA-M007", "unknown local #{symbol}", instruction)
        end

        def check_store(block, instruction)
          local = local_of(block, instruction, instruction.local)
          expect_type(block, instruction, @value_types.fetch(instruction.source), local.type, "stored value")
        end

        def check_call(block, instruction)
          callee = @functions[instruction.callee]
          fail_block(block, "LUMA-M007", "unknown function #{instruction.callee}", instruction) unless callee
          check_arity(block, instruction, callee)
          param_types = callee.locals.to_h { |local| [local.symbol, local.type] }
          callee.params.zip(instruction.arguments).each do |param, argument|
            expect_type(block, instruction, @value_types.fetch(argument), param_types.fetch(param), "argument")
          end
        end

        def check_arity(block, instruction, callee)
          return if callee.params.length == instruction.arguments.length

          fail_block(block, "LUMA-M007", "call to #{callee.name} passes #{instruction.arguments.length} arguments, " \
                                         "expected #{callee.params.length}", instruction)
        end

        def check_terminator_types(block)
          terminator = block.terminator
          case terminator
          when Branch then check_value_type(block, terminator, terminator.condition, @types.id_of(:Bool),
                                            "branch condition")
          when Return then check_value_type(block, terminator, terminator.value, @function.return_type,
                                            "returned value")
          end
        end

        def check_value_type(block, instruction, value, expected, what)
          expect_type(block, instruction, @value_types.fetch(value), expected, what)
        end

        def expect_type(block, instruction, actual, expected, what)
          return if actual == expected

          message = "#{what} has type #{@types.name_of(actual)}, expected #{@types.name_of(expected)}"
          fail_block(block, "LUMA-M008", message, instruction)
        end
      end
    end
  end
end
