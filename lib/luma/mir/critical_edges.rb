# frozen_string_literal: true

module Luma
  module MIR
    # critical edge(後続が2つ以上のブロックから、前任が2つ以上のブロックへの辺)の分割(設計書6節、ADR 0028 第5節)。
    # phiを辺上のコピーに戻すとき、コピーは前任ブロックの末尾に置く。前任が2つの後続を持つと、もう一方の辺でも
    # コピーが実行されてしまうので、phiを持つ合流ブロックへの辺に、空の中継ブロック(jumpだけ)を挟む。
    # 新しいブロックのIDは既存の最大+1から。phiのキー(前任のBlockId)も付け替える。
    module CriticalEdges
      module_function

      def split(function)
        return function unless function.form == :ssa

        Splitter.new(function).split
      end

      # 1つの関数の分割。
      class Splitter
        def initialize(function)
          @function = function
          @next_id = function.blocks.map { |block| block.id.index }.max + 1
          @added = []
          @renamed = Hash.new { |hash, target| hash[target] = {} } # 合流ブロック → { 元の前任 → 中継ブロック }
          @pred_counts = count_predecessors(function)
          @phi_blocks = function.blocks.select { |block| block.instructions.first.is_a?(Phi) }.to_set(&:id)
        end

        def split
          blocks = @function.blocks.map { |block| split_block(block) }
          return @function if @added.empty?

          @function.with(blocks: blocks.map { |block| rekey_phis(block) } + @added)
        end

        private

        def count_predecessors(function)
          counts = Hash.new(0)
          function.blocks.each { |block| block.terminator.successors.each { |target| counts[target] += 1 } }
          counts
        end

        def critical?(target) = @phi_blocks.include?(target) && @pred_counts[target] > 1

        def split_block(block)
          terminator = block.terminator
          return block unless terminator.is_a?(Branch)

          then_target = relay(block, terminator.then_target)
          else_target = relay(block, terminator.else_target)
          Block.new(id: block.id, instructions: block.instructions,
                    terminator: terminator.with(then_target: then_target, else_target: else_target))
        end

        # critical edgeなら中継ブロックを作ってそのIDを、そうでなければ元の先を返す。
        def relay(block, target)
          return target unless critical?(target)

          id = BlockId.new(@next_id)
          @next_id += 1
          @added << Block.new(id: id, instructions: [],
                              terminator: Jump.new(target: target, span: block.terminator.span))
          @renamed[target][block.id] = id
          id
        end

        def rekey_phis(block)
          map = @renamed[block.id]
          return block if map.empty?

          instructions = block.instructions.map do |instruction|
            next instruction unless instruction.is_a?(Phi)

            instruction.with(sources: instruction.sources.transform_keys { |pred| map.fetch(pred, pred) })
          end
          Block.new(id: block.id, instructions: instructions, terminator: block.terminator)
        end
      end
    end
  end
end
