# frozen_string_literal: true

module Luma
  module MIR
    class Optimizer
      # ブロック併合(pass名 merge-blocks)。`A: jump B` で、Bの前任がAだけなら、BをAの末尾につなげる。
      # 分岐の畳み込みの後に残る直線の連鎖を1つのブロックにして、出力を読みやすくする。
      # Bのphiは入力が1つなので、その値で置き換える。
      class MergeBlocks
        PASS = "merge-blocks"

        def initialize(context)
          @context = context
        end

        def run(function)
          loop do
            pair = mergeable(function)
            return function unless pair

            function = merge(function, *pair)
          end
        end

        private

        def mergeable(function)
          counts = Hash.new(0)
          function.blocks.each { |block| block.terminator.successors.uniq.each { |target| counts[target] += 1 } }
          blocks = function.blocks.to_h { |block| [block.id, block] }
          function.blocks.each do |block|
            target = merge_target(block, function.entry, counts)
            return [block, blocks.fetch(target)] if target
          end
          nil
        end

        def merge_target(block, entry, counts)
          return unless block.terminator.is_a?(Jump)

          target = block.terminator.target
          target if target != block.id && target != entry && counts[target] == 1
        end

        def merge(function, head, tail)
          phis, body = tail.instructions.partition { |instruction| instruction.is_a?(Phi) }
          note(head, tail)
          merged = Block.new(id: head.id, instructions: head.instructions + body, terminator: tail.terminator)
          blocks = function.blocks.reject { |block| block.id == tail.id }.map do |block|
            rekey(block.id == head.id ? merged : block, tail.id, head.id)
          end
          Operands.replace_in(function.with(blocks: blocks), copy_aliases(phis, head.id))
        end

        def note(head, tail)
          @context.note(pass: PASS, rule: "merge-blocks", before: head.terminator, after: nil,
                        reason: "#{tail.id} has #{head.id} as its only predecessor, so it is appended to #{head.id}")
        end

        # tailのphiは入力が1つ(headからだけ)なので、その値の別名。
        def copy_aliases(phis, head_id)
          Operands.resolve(phis.to_h { |phi| [phi.dest, phi.sources.fetch(head_id)] })
        end

        # tailへの辺だった入力は、headからの辺になる(tailの後続ブロックのphi)。
        def rekey(block, old, new)
          instructions = block.instructions.map do |instruction|
            next instruction unless instruction.is_a?(Phi) && instruction.sources.key?(old)

            instruction.with(sources: instruction.sources.transform_keys { |pred| pred == old ? new : pred })
          end
          Block.new(id: block.id, instructions: instructions, terminator: block.terminator)
        end
      end
    end
  end
end
