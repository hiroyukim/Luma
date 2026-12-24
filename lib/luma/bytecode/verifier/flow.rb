# frozen_string_literal: true

require_relative "effects"

module Luma
  module Bytecode
    class Verifier
      # 1つのコード領域の前向きデータフロー解析。状態は「スタックの型の列」と「ローカルの型(nilは未初期化)の列」。
      # 到達可能な命令を番号の小さい順に処理し、分岐の合流では高さと型の一致を要求する。ローカルは合流で
      # 共通部分だけを残す(片方で未初期化なら未初期化)。状態は有限の束なので必ず止まる。
      class Flow
        include Reporting
        include Effects

        def initialize(program, region)
          @program = program
          @region = region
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
          apply(index, instruction, stack, locals)
          state = [stack, locals]
          case instruction.opcode
          when :RETURN, :RETURN_UNWIND, :HALT then []
          when :JUMP then [[instruction.operand, state]]
          when :JUMP_IF_FALSE then fall_through(index, state) + [[instruction.operand, state]]
          else fall_through(index, state)
          end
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
