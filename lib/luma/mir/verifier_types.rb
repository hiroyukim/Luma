# frozen_string_literal: true

module Luma
  module MIR
    class Verifier
      # 参照と型の検査(M007・M008)。Verifierが使う。
      module TypeChecks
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
          end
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
