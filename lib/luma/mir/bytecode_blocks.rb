# frozen_string_literal: true

module Luma
  module MIR
    class BytecodeGen
      # doブロックと最小閉包(ADR 0021・0052)の出力。BytecodeGenが使う(@slots・@starts・@patches・@blocks・@value_types・@defer_exits・
      # emit・patch・next_slot・generate_blocks・prepare はBytecodeGen側)。既存の命令(MAKE_BLOCK・BLOCK_END・CALL_BLOCK・ARRAY_LEN)
      # だけを使い、VM・Verifier・`.lbc` は変えない。
      # VMの閉包は、本体の入口と、作ったフレームの組で、本体は関数の命令列の途中に置く(ローカルのslotを共有するため)。そこでMIRの本体関数を、
      # MAKE_BLOCKとBLOCK_ENDの間に展開する(MakeBlockごとに1回)。本体が共有するローカル(captures)は、作った関数のslotをそのまま指し、
      # 引数と本体だけのローカル・値は、作った関数のslotの続きに割り当てる。本体の先頭は、引数(積んだ順)を最後の引数から STORE_LOCAL する。
      # 本体の Return は、値をスタックへ積んで BLOCK_END へjumpする(VMは BLOCK_END で呼出し元へ戻る)。
      module Blocks
        private

        # 閉包を作る MakeBlock・呼ぶ CallBlock・配列の長さ ArrayLen。
        def generate_closure_operation(instruction, span)
          case instruction
          when MakeBlock then generate_make_block(instruction)
          when CallBlock
            instruction.arguments.each { |argument| emit(:LOAD_LOCAL, @slots.fetch(argument), span) }
            emit(:CALL_BLOCK, [@slots.fetch(instruction.closure), instruction.arguments.length], span)
          else
            emit(:LOAD_LOCAL, @slots.fetch(instruction.array), span)
            emit(:ARRAY_LEN, nil, span)
          end
        end

        def generate_make_block(instruction)
          start = emit(:MAKE_BLOCK, nil, instruction.span)
          finish = generate_block_body(@block_bodies.fetch(instruction.callee))
          @instructions[start] = Bytecode::Instruction.new(opcode: :MAKE_BLOCK,
                                                           operand: [finish, block_type_index(instruction.type)])
        end

        # 本体を展開し、BLOCK_ENDの番号を返す。
        def generate_block_body(body)
          saved = [@slots, @starts, @patches, @blocks, @value_types, @defer_exits, @block_exits]
          shared = body.captures.to_h { |symbol| [symbol, @slots.fetch(symbol)] }
          body = prepare(body)
          assign_block_slots(body, shared)
          @defer_exits = nil
          @block_exits = []
          body.params.reverse_each { |param| emit(:STORE_LOCAL, @slots.fetch(param), body.span) }
          generate_blocks(body)
          finish = emit(:BLOCK_END, nil, body.span)
          @block_exits.each { |at| patch(at, finish) }
          finish
        ensure
          @slots, @starts, @patches, @blocks, @value_types, @defer_exits, @block_exits = saved
        end

        def assign_block_slots(body, shared)
          @slots = shared.dup
          (body.params + body.locals.map(&:symbol)).each { |symbol| @slots[symbol] ||= next_slot }
          @value_types = {}
          body.blocks.each do |block|
            block.instructions.each do |instruction|
              next unless instruction.dest

              @slots[instruction.dest] = next_slot
              @value_types[instruction.dest] = instruction.type
            end
          end
        end

        # ブロック型表(Bytecode::Program#block_types)は、使った関数型を現れた順に並べる(MAKE_BLOCK が添字で参照する)。
        def block_type_index(type)
          name = type_name(type)
          @block_types << name unless @block_types.include?(name)
          @block_types.index(name)
        end
      end
    end
  end
end
