# frozen_string_literal: true

module Luma
  module MIR
    class BytecodeGen
      # deferの登録(DeferPush)と資源の組込みの出力(ADR 0020・0048)。BytecodeGenが使う(@slots・@starts・@patches・@blocks・
      # @value_types・emit・patch・next_slot・generate_blocks・prepare はBytecodeGen側)。
      # 既存の命令(DEFER・DEFER_END・RES_OPEN・RES_CLOSE)だけを使い、VM・Verifier・`.lbc` は変えない。
      # VMは本体を関数の中の領域として持ち、登録時にフレームのローカル全体の写しを取る。そこでMIRの本体関数を、DEFERとDEFER_ENDの間に
      # 展開する(DeferPushごとに1回)。本体の仮引数は、登録時の値(親の値のslot)を指す。この値のslotは写しにも含まれるので、
      # 本体は「登録時の値」を同じslot番号で読める。本体のその他のローカルと値は、親のslotの続きに割り当てる。
      module Defers
        private

        # deferの本体は、登録する関数の中の領域として展開する(ADR 0048)ので、バイトコードの関数にしない。
        # 関数の索引を作り、バイトコードの関数にする関数(本体以外)を返す。
        def index_functions(program)
          @defer_bodies = program.functions.select(&:defer_body).to_h { |function| [function.symbol, function] }
          @block_bodies = program.functions.select(&:block_body).to_h { |function| [function.symbol, function] }
          emitted = program.functions.reject { |function| function.defer_body || function.block_body }
          @index = emitted.each_with_index.to_h { |function, i| [function.symbol, i] }
          emitted
        end

        # DeferPush(登録)と ResourceOp(資源の開閉)。
        def generate_defer_operation(instruction, span)
          if instruction.is_a?(MakeBlock) || instruction.is_a?(CallBlock) ||
             instruction.is_a?(ArrayLen)
            return generate_closure_operation(instruction,
                                              span)
          end

          return generate_resource_op(instruction, span) if instruction.is_a?(ResourceOp)

          generate_defer(instruction)
        end

        def generate_defer(instruction)
          start = emit(:DEFER, nil, instruction.span)
          finish = generate_defer_body(@defer_bodies.fetch(instruction.callee), instruction.arguments)
          patch(start, finish)
          emit(:CONST, add_constant(UNIT), instruction.span) # 登録の値(Unit)。この後 STORE_LOCAL で値のslotへ入る
        end

        # 本体のブロックを展開し、DEFER_ENDの番号を返す。本体のreturnは、DEFER_ENDへのjumpにする(VMはDEFER_ENDで本体を止める)。
        def generate_defer_body(body, arguments)
          saved = [@slots, @starts, @patches, @blocks, @value_types, @defer_exits, @block_exits]
          captured = arguments.map { |argument| @slots.fetch(argument) }
          body = prepare(body)
          assign_body_slots(body, captured)
          @defer_exits = []
          @block_exits = nil
          generate_blocks(body)
          finish = emit(:DEFER_END, nil, body.span)
          @defer_exits.each { |at| patch(at, finish) }
          finish
        ensure
          @slots, @starts, @patches, @blocks, @value_types, @defer_exits, @block_exits = saved
        end

        def assign_body_slots(body, captured)
          @slots = body.params.zip(captured).to_h
          body.locals.each { |local| @slots[local.symbol] ||= next_slot }
          @value_types = {}
          body.blocks.each do |block|
            block.instructions.each do |instruction|
              next unless instruction.dest

              @slots[instruction.dest] = next_slot
              @value_types[instruction.dest] = instruction.type
            end
          end
        end

        def generate_resource_op(instruction, span)
          emit(:LOAD_LOCAL, @slots.fetch(instruction.source), span)
          emit(instruction.op == :open ? :RES_OPEN : :RES_CLOSE, nil, span)
        end
      end
    end
  end
end
