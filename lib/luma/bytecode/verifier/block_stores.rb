# frozen_string_literal: true

module Luma
  module Bytecode
    class Verifier
      # ブロック本体のSTORE_LOCALの検査(ADR 0054)。Flowが使う。
      module BlockStores
        private

        # ブロックの本体は作ったフレームのローカルを共有する(ADR 0021)ので、本体の中のSTORE_LOCALは外側の型を壊せない
        # (ADR 0054)。(1) MAKE_BLOCKの時点で型が決まっているslotには同じ型だけ、(2) その時点で未初期化のslotは、
        # 本体が書いたなら領域内のすべての書込みが同じ型であること。
        def check_block_store(index, instruction, stack)
          return unless instruction.opcode == :STORE_LOCAL && !stack.empty?

          slot = instruction.operand
          type = stack.last
          makes = enclosing_makes(index)
          makes.each do |make|
            known = @states[make][1][slot]
            next unless known && known != type

            fail_at(index, "LUMA-V018", "block body stores #{type} into local #{slot}, " \
                                        "which holds #{known} where the block is made")
          end
          @block_slots << slot if makes.any? { |make| @states[make][1][slot].nil? }
          check_shared_slot(index, slot, type)
        end

        def check_shared_slot(index, slot, type)
          @store_types[slot] |= [type]
          return unless @block_slots.include?(slot) && @store_types[slot].length > 1

          fail_at(index, "LUMA-V018", "local #{slot} is written inside a block body, so every store to it " \
                                      "must have one type, got #{@store_types[slot].inspect}")
        end

        # indexを本体に含むMAKE_BLOCKの命令番号(内側から外側へ)。到達済みのもののみ。
        def enclosing_makes(index)
          @region.range.select do |i|
            instruction = @program.instructions[i]
            instruction.opcode == :MAKE_BLOCK && i < index && index <= instruction.operand[0] && @states[i]
          end.reverse
        end
      end
    end
  end
end
