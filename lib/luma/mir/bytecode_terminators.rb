# frozen_string_literal: true

module Luma
  module MIR
    class BytecodeGen
      # 終端と低水準の出力。BytecodeGenが使う(状態はBytecodeGenが持つ)。
      module Terminators
        private

        # ブロックを並び順に出し、分岐先を埋める。関数の本体と、deferの本体(ADR 0048)が使う。
        def generate_blocks(function)
          @starts = {}
          @patches = []
          function.blocks.each_with_index do |block, i|
            @starts[block.id] = @instructions.length
            block.instructions.each { |instruction| generate_instruction(instruction) }
            generate_terminator(block, function.blocks[i + 1]&.id)
          end
          @patches.each { |at, target| patch(at, @starts.fetch(target)) }
        end

        def generate_terminator(block, next_id)
          terminator = block.terminator
          span = terminator.span
          case terminator
          when Jump
            emit_edge_copies(block.id, terminator.target, span)
            jump_unless_next(terminator.target, next_id, span)
          when Branch
            emit(:LOAD_LOCAL, @slots.fetch(terminator.condition), span)
            @patches << [emit(:JUMP_IF_FALSE, nil, span), terminator.else_target]
            jump_unless_next(terminator.then_target, next_id, span)
          when Return then generate_return(terminator, span)
          when Trap then generate_trap(terminator, block.id)
          end
        end

        # deferの本体(@defer_exitsが配列)のreturnは、関数から戻らず、本体の終わり(DEFER_END)へ飛ぶ。値(Unit)は使わない。
        def generate_return(terminator, span)
          return generate_block_return(terminator, span) if @block_exits
          return @defer_exits << emit(:JUMP, nil, span) if @defer_exits

          emit(:LOAD_LOCAL, @slots.fetch(terminator.value), span)
          emit(:RETURN, nil, span)
        end

        # ブロックの本体のreturnは、関数から戻らず、値をスタックへ積んで本体の終わり(BLOCK_END)へ飛ぶ(ADR 0052)。
        def generate_block_return(terminator, span)
          emit(:LOAD_LOCAL, @slots.fetch(terminator.value), span)
          @block_exits << emit(:JUMP, nil, span)
        end

        # phiの辺上のコピー。全ての入力を先に読んでから書く(並列コピー。phi同士が互いを参照しても壊れない)。
        # スタックVMなので、全てLOADしてから逆順にSTOREすればよい。分岐の辺はcritical edge分割で必ずここへ来ない。
        def emit_edge_copies(from, target, span)
          phis = @blocks.fetch(target).instructions.take_while { |instruction| instruction.is_a?(Phi) }
          phis.each { |phi| emit(:LOAD_LOCAL, @slots.fetch(phi.sources.fetch(from)), span) }
          phis.reverse_each { |phi| emit(:STORE_LOCAL, @slots.fetch(phi.dest), span) }
        end

        def jump_unless_next(target, next_id, span)
          @patches << [emit(:JUMP, nil, span), target] unless target == next_id
        end

        # 必ずtrapする除算。VMが LUMA-R001 を、この終端のSpan・演算子で報告する。除算の後の POP と JUMP は、Verifierが
        # 関数の終わりを越えないと確かめるための形で、実行されない。
        def generate_trap(terminator, block_id)
          span = terminator.span
          emit(:CONST, add_constant(1), span)
          emit(:CONST, add_constant(0), span)
          emit(terminator.operator == "/" ? :DIV : :REM, nil, span)
          emit(:POP, nil, span)
          @patches << [emit(:JUMP, nil, span), block_id]
        end

        def add_constant(value)
          found = @constants.index { |c| c.instance_of?(value.class) && c == value }
          return found if found

          @constants << value
          @constants.length - 1
        end

        def emit(opcode, operand, span)
          @instructions << Bytecode::Instruction.new(opcode: opcode, operand: operand)
          @spans << span
          @instructions.length - 1
        end

        def patch(at, target)
          @instructions[at] = Bytecode::Instruction.new(opcode: @instructions[at].opcode, operand: target)
        end
      end
    end
  end
end
