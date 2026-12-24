# frozen_string_literal: true

module Luma
  module MIR
    class Optimizer
      # 到達不能ブロックの削除(pass名 unreachable-blocks)。entryから辿れないブロックを消し、残るブロックのphiから、
      # 消えた前任ブロックからの入力を取り除く。畳んだ分岐の先で起きる。Trap終端へ至る辺は、分岐が残る限り保存される。
      class UnreachableBlocks
        PASS = "unreachable-blocks"

        def initialize(context)
          @context = context
        end

        def run(function)
          reachable = reachable_ids(function)
          return function if function.blocks.all? { |block| reachable.include?(block.id) }

          function.blocks.reject { |block| reachable.include?(block.id) }.each do |block|
            @context.note(pass: PASS, rule: "remove-block", before: block.terminator, after: nil,
                          reason: "#{block.id} is unreachable: no path from the entry block reaches it")
          end
          kept = function.blocks.select { |block| reachable.include?(block.id) }
          function.with(blocks: kept.map { |block| prune_phis(block, reachable) })
        end

        private

        def reachable_ids(function)
          blocks = function.blocks.to_h { |block| [block.id, block] }
          seen = Set.new([function.entry])
          pending = [function.entry]
          until pending.empty?
            blocks.fetch(pending.pop).terminator.successors.each { |target| pending << target if seen.add?(target) }
          end
          seen
        end

        def prune_phis(block, reachable)
          instructions = block.instructions.map { |instruction| prune_phi(instruction, reachable) }
          Block.new(id: block.id, instructions: instructions, terminator: block.terminator)
        end

        def prune_phi(instruction, reachable)
          return instruction unless instruction.is_a?(Phi)

          sources = instruction.sources.slice(*reachable)
          return instruction if sources.length == instruction.sources.length

          pruned = instruction.with(sources: sources)
          @context.note(pass: PASS, rule: "prune-phi-input", before: instruction, after: pruned,
                        reason: "inputs from removed predecessor blocks are dropped")
          pruned
        end
      end
    end
  end
end
