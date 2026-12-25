# frozen_string_literal: true

module Luma
  module MIR
    # 関数のうち、ブロックの本体と作った関数が共有するため、SSAの値にせずメモリ(LoadLocal/StoreLocal)に残すローカルの集合(ADR 0052)。
    # 本体が共有するもの(captures)と、その関数が作るブロックが共有するもの。コンパイラの内部の分類で、利用者には見えない。
    module SharedLocals
      module_function

      # functions は {SymbolId => Function}。
      def of(function, functions)
        shared = function.captures.to_set
        function.blocks.each do |block|
          block.instructions.grep(MakeBlock).each do |make|
            shared.merge(functions.fetch(make.callee).captures) if functions.key?(make.callee)
          end
        end
        shared
      end
    end

    class Verifier
      # doブロックの検査(M019・M020・M021、ADR 0052)。TypeChecksが使う(@types・@value_types・@functions・@function・fail_block・
      # expect_type・array_element はVerifier側)。
      # M019: MakeBlock の呼出し先が block 本体でない、または結果の型が本体の仮引数・戻り型から決まる関数型と違う。
      # M020: CallBlock の閉包が関数型の値でない、または引数の個数・型・結果の型が関数型と合わない。
      # M021: block 本体の誤用(Call で呼ぶ・defer本体と兼ねる・共有するローカルが本体のローカルに無い・本体でない関数が captures を持つ)。
      module BlockChecks
        private

        def check_closure(block, instruction)
          case instruction
          when MakeBlock then check_make_block(block, instruction)
          when CallBlock then check_call_block(block, instruction)
          else check_array_len(block, instruction)
          end
        end

        def check_make_block(block, instruction)
          callee = @functions[instruction.callee]
          fail_block(block, "LUMA-M007", "unknown function #{instruction.callee}", instruction) unless callee
          unless callee.block_body
            fail_block(block, "LUMA-M019", "make_block of #{callee.name}, which is not a block body function",
                       instruction)
          end
          expected = block_type_of(callee)
          return if expected == [@types.function_params(instruction.type), @types.function_return(instruction.type)]

          fail_block(block, "LUMA-M019", "make_block result has type #{@types.display_name(instruction.type)}, " \
                                         "which does not match the parameters and return type of #{callee.name}",
                     instruction)
        end

        # [仮引数の型の列, 戻り型]
        def block_type_of(callee)
          types = callee.locals.to_h { |local| [local.symbol, local.type] }
          [callee.params.map { |param| types.fetch(param) }, callee.return_type]
        end

        def check_call_block(block, instruction)
          closure = @value_types.fetch(instruction.closure)
          unless @types.function?(closure)
            fail_block(block, "LUMA-M020", "call_block of #{instruction.closure}, which has type " \
                                           "#{@types.display_name(closure)}, not a function type", instruction)
          end
          check_block_arguments(block, instruction, @types.function_params(closure))
          expect_call_result(block, instruction, @types.function_return(closure))
        end

        def check_block_arguments(block, instruction, params)
          if params.length != instruction.arguments.length
            fail_block(block, "LUMA-M020", "call_block passes #{instruction.arguments.length} arguments, " \
                                           "expected #{params.length}", instruction)
          end
          params.zip(instruction.arguments).each do |param, argument|
            actual = @value_types.fetch(argument)
            next if actual == param

            fail_block(block, "LUMA-M020", "block argument has type #{@types.display_name(actual)}, " \
                                           "expected #{@types.display_name(param)}", instruction)
          end
        end

        def expect_call_result(block, instruction, expected)
          return if instruction.type == expected

          fail_block(block, "LUMA-M020", "call_block result has type #{@types.display_name(instruction.type)}, " \
                                         "expected #{@types.display_name(expected)}", instruction)
        end

        def check_array_len(block, instruction)
          array_element(block, instruction, @value_types.fetch(instruction.array), "array_len operand")
          expect_type(block, instruction, instruction.type, @types.id_of(:Int), "array_len result")
        end

        # 関数の形(block本体の captures)。
        def check_block_shape
          function = @function
          if function.block_body && function.defer_body
            fail_at("LUMA-M021", "#{function.name} is both a defer body and a block body", function.span)
          end
          return if function.captures.all? do |symbol|
            @locals.key?(symbol)
          end && (function.block_body || function.captures.empty?)

          fail_at("LUMA-M021", "#{function.name} shares locals that it does not declare (or is not a block body)",
                  function.span)
        end
      end
    end
  end
end
