# frozen_string_literal: true

module Luma
  module MIR
    # ローカルの生存解析(pruned SSA用)。SSABuilderが使う。ブロックの入口で「後で読まれる」ローカルの集合を、
    # 逆向きのデータフロー(live_in = 先に読まれる ∪ (live_out − 書かれる))の不動点として求める。
    module SSALiveness
      private

      def live_in_sets(function, blocks)
        summaries = blocks.transform_values { |block| summarize(block) }
        live_in = blocks.transform_values { Set.new }
        nil while update_live_in(function, summaries, live_in)
        live_in
      end

      # 1周更新して、変化があったかを返す。
      def update_live_in(function, summaries, live_in)
        changed = false
        function.blocks.reverse_each do |block|
          used, written = summaries.fetch(block.id)
          out = block.terminator.successors.reduce(Set.new) { |acc, target| acc | live_in.fetch(target) }
          updated = used | (out - written)
          next if updated == live_in.fetch(block.id)

          live_in[block.id] = updated
          changed = true
        end
        changed
      end

      # [ブロック内で、書く前に読まれるローカル, ブロック内で書かれるローカル]
      def summarize(block)
        used = Set.new
        written = Set.new
        block.instructions.each do |instruction|
          case instruction
          when LoadLocal then used << instruction.local unless written.include?(instruction.local)
          when StoreLocal then written << instruction.local
          end
        end
        [used, written]
      end
    end
  end
end
