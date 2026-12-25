# frozen_string_literal: true

module Luma
  module MIR
    class Verifier
      # 呼出し(Call)・deferの登録(DeferPush)・資源命令の検査(M007・M008・M017・M018、ADR 0048・0049)。Verifierが使う。
      # M017: DeferPush の呼出し先が無い・defer本体でない・引数の個数や型が仮引数と合わない・本体の戻り型や結果がUnitでない。
      # M018: defer本体をCallで呼ぶ、または本体の中でDeferPush(ADR 0020 T029: deferのネストは禁止)。
      module DeferChecks
        private

        def check_call_or_defer(block, instruction)
          case instruction
          when Call then check_call(block, instruction)
          when DeferPush then check_defer_push(block, instruction)
          else check_resource_op(block, instruction)
          end
        end

        def check_call(block, instruction)
          callee = @functions[instruction.callee]
          fail_block(block, "LUMA-M007", "unknown function #{instruction.callee}", instruction) unless callee
          if callee.defer_body
            fail_block(block, "LUMA-M018", "call to the defer body #{callee.name}; only defer_push may register it",
                       instruction)
          end
          if callee.block_body
            fail_block(block, "LUMA-M021", "call to the block body #{callee.name}; only make_block creates its closure",
                       instruction)
          end
          check_arity(block, instruction, callee)
          check_argument_types(block, instruction, callee, "LUMA-M008")
        end

        def check_arity(block, instruction, callee, code = "LUMA-M007")
          return if callee.params.length == instruction.arguments.length

          fail_block(block, code, "#{instruction.class.name.split('::').last} of #{callee.name} passes " \
                                  "#{instruction.arguments.length} arguments, expected #{callee.params.length}",
                     instruction)
        end

        def check_argument_types(block, instruction, callee, code)
          types = callee.locals.to_h { |local| [local.symbol, local.type] }
          callee.params.zip(instruction.arguments).each do |param, argument|
            next if @value_types.fetch(argument) == types.fetch(param)

            expected = @types.name_of(types.fetch(param))
            fail_block(block, code, "argument has type #{@types.name_of(@value_types.fetch(argument))}, " \
                                    "expected #{expected}", instruction)
          end
        end

        def check_defer_push(block, instruction)
          if @function.defer_body
            fail_block(block, "LUMA-M018", "a defer body cannot register another defer", instruction)
          end
          callee = @functions[instruction.callee]
          unless callee&.defer_body
            fail_block(block, "LUMA-M017", "defer_push of #{instruction.callee}, which is not a defer body function",
                       instruction)
          end
          check_unit_types(block, instruction, callee)
          check_arity(block, instruction, callee, "LUMA-M017")
          check_argument_types(block, instruction, callee, "LUMA-M017")
        end

        def check_unit_types(block, instruction, callee)
          unit = @types.id_of(:Unit)
          return if instruction.type == unit && callee.return_type == unit

          fail_block(block, "LUMA-M017", "defer_push and the defer body #{callee.name} must have type Unit",
                     instruction)
        end

        # open: Stringを受けてIntを返す。close: Intを受けてUnitを返す(型の不一致はM008)。
        def check_resource_op(block, instruction)
          open = instruction.op == :open
          source = @value_types.fetch(instruction.source)
          expect_type(block, instruction, source, @types.id_of(open ? :String : :Int), "resource_op source")
          expect_type(block, instruction, instruction.type, @types.id_of(open ? :Int : :Unit), "resource_op result")
        end
      end
    end
  end
end
