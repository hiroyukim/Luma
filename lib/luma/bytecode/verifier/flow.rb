# frozen_string_literal: true

require_relative "effects"
require_relative "block_stores"

module Luma
  module Bytecode
    class Verifier
      # 1つのコード領域の前向きデータフロー解析。状態は「スタックの型の列」と「ローカルの型(nilは未初期化)の列」。
      # 到達可能な命令を番号の小さい順に処理し、分岐の合流では高さと型の一致を要求する。ローカルは合流で
      # 共通部分だけを残す(片方で未初期化なら未初期化)。状態は有限の束なので必ず止まる。
      class Flow
        include Reporting
        include Effects
        include BlockStores

        def initialize(program, region)
          @program = program
          @region = region
          @store_types = Hash.new { |hash, slot| hash[slot] = [] }
          @block_slots = []
        end

        def check
          locals = Array.new(@region.locals)
          @region.function&.params&.each_with_index { |type, i| locals[i] = type }
          first = @region.range.first
          @states = { first => [[], locals] }
          pending = [first]
          until pending.empty?
            index = pending.min
            pending.delete(index)
            successors(index).each { |target, state| pending << target if merge_changed?(index, target, state) }
          end
        end

        private

        # targetの状態へstateを合流させる。状態が変わって再解析が要るならtrue。
        def merge_changed?(from, target, state)
          known = @states[target]
          unless known
            @states[target] = state
            return true
          end

          if known[0] != state[0]
            fail_at(from, "LUMA-V008", "branch merge at #{target}: stack #{known[0].inspect} vs #{state[0].inspect}")
          end
          locals = known[1].zip(state[1]).map { |a, b| a == b ? a : nil }
          return false if locals == known[1]

          @states[target] = [known[0], locals]
          true
        end

        def successors(index)
          instruction = @program.instructions[index]
          stack = @states[index][0].dup
          locals = @states[index][1].dup
          check_block_store(index, instruction, stack)
          apply(index, instruction, stack, locals)
          state = [stack, locals]
          case instruction.opcode
          when :RETURN, :RETURN_UNWIND, :HALT then []
          when :JUMP then [[instruction.operand, state]]
          when :JUMP_IF_FALSE then fall_through(index, state) + [[instruction.operand, state]]
          else region_successors(index, instruction, state)
          end
        end

        # deferとブロックの領域の出入り口(ADR 0020・0021)。それ以外は次の命令へ進む。
        def region_successors(index, instruction, state)
          case instruction.opcode
          when :DEFER then defer_successors(index, instruction, state)
          when :DEFER_END then check_defer_end(index, state[0]) || []
          when :MAKE_BLOCK then block_successors(index, instruction, state)
          when :BLOCK_END then check_block_end(index, state[0]) || []
          else fall_through(index, state)
          end
        end

        # DEFERの後は、本体を飛ばした先(DEFER_ENDの次)へ進む。本体はVMが後で実行するので、同じ状態から別に解析する。
        def defer_successors(index, instruction, state)
          after = instruction.operand + 1
          fail_at(index, "LUMA-V005", "code may fall off its end without RETURN") unless @region.range.cover?(after)
          [[after, state], [index + 1, state]]
        end

        # 本体は、始まりと同じスタックの高さと型で終わる(値を残さず、下の値も消さない)。
        def check_defer_end(index, stack)
          start = @region.range.find do |i|
            instruction = @program.instructions[i]
            instruction.opcode == :DEFER && instruction.operand == index
          end
          return if stack == @states[start][0]

          fail_at(index, "LUMA-V016", "defer body must leave the stack as it found it: " \
                                      "#{@states[start][0].inspect} vs #{stack.inspect}")
        end

        # MAKE_BLOCKの後は、本体を飛ばした先(BLOCK_ENDの次)へ進む。本体は呼ばれたときに実行されるので、引数だけを
        # スタックに積んだ状態(ローカルはMAKE_BLOCKの時点のもの)から別に解析する。
        def block_successors(index, instruction, state)
          after = instruction.operand[0] + 1
          fail_at(index, "LUMA-V005", "code may fall off its end without RETURN") unless @region.range.cover?(after)
          type = @program.block_types[instruction.operand[1]]
          [[after, state], [index + 1, [Types.function_params(type).dup, state[1].dup]]]
        end

        # 本体は、結果の値をちょうど1つ(ブロックの戻り型)だけ残して終わる。
        def check_block_end(index, stack)
          start = @region.range.find do |i|
            instruction = @program.instructions[i]
            instruction.opcode == :MAKE_BLOCK && instruction.operand[0] == index
          end
          expected = Types.function_return(@program.block_types[@program.instructions[start].operand[1]])
          unless stack.length == 1
            fail_at(index, "LUMA-V017",
                    "a block body must end with exactly one value (its result), got #{stack.length}")
          end
          expect(index, stack.first, expected, "value of the block")
          nil
        end

        # 次の命令へ進む。領域の終端を越える(RETURN/HALTで終わらない)なら不正。
        def fall_through(index, state)
          return [[index + 1, state]] if @region.range.cover?(index + 1)

          fail_at(index, "LUMA-V005", "code may fall off its end without RETURN")
        end
      end
    end
  end
end
