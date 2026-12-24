# frozen_string_literal: true

module Luma
  module MIR
    # 支配関係(設計書6節、ADR 0028 第2節)。直近支配ノード(idom)は Cooper・Harvey・Kennedy の反復法
    # (逆後順で、前任の idom の交わりを求める)、支配辺境は「合流点の前任から idom まで登る」方法で求める。
    # entryから到達できるブロックだけを扱う(検証器がM002で到達不能を拒否した後に使う)。
    class Dominance
      attr_reader :reverse_postorder

      def initialize(function)
        @entry = function.entry
        @successors = function.blocks.to_h { |block| [block.id, block.terminator.successors] }
        @reverse_postorder = postorder.reverse.freeze
        @predecessors = compute_predecessors
        @idom = compute_idoms
        @frontier = compute_frontiers
      end

      def predecessors(id) = @predecessors.fetch(id)

      def idom(id) = @idom.fetch(id)

      def children(id) = @children.fetch(id)

      def frontier(id) = @frontier.fetch(id)

      # aがbを支配するか(反射的: 自分自身も支配する)。
      def dominates?(first, second)
        node = second
        node = @idom.fetch(node) while node && node != first
        !node.nil?
      end

      private

      # 明示的な反復深さ優先(Rubyの再帰に依存しない)。
      def postorder
        order = []
        seen = Set.new([@entry])
        stack = [[@entry, @successors.fetch(@entry).dup]]
        until stack.empty?
          id, rest = stack.last
          nxt = rest.shift
          if nxt.nil?
            order << id
            stack.pop
          elsif seen.add?(nxt)
            stack << [nxt, @successors.fetch(nxt).dup]
          end
        end
        order
      end

      def compute_predecessors
        preds = @reverse_postorder.to_h { |id| [id, []] }
        @reverse_postorder.each do |id|
          @successors.fetch(id).uniq.each { |target| preds.fetch(target) << id }
        end
        preds
      end

      def compute_idoms
        @rank = @reverse_postorder.each_with_index.to_h
        idom = { @entry => nil }
        changed = true
        while changed
          changed = false
          @reverse_postorder.drop(1).each do |id|
            candidate = candidate_idom(id, idom)
            next if idom.key?(id) && idom[id] == candidate

            idom[id] = candidate
            changed = true
          end
        end
        build_children(idom)
        idom
      end

      # すでにidomが決まった前任の、共通の支配ノード(の最も近いもの)。
      def candidate_idom(id, idom)
        processed = @predecessors.fetch(id).select { |pred| idom.key?(pred) }
        processed.reduce { |first, second| intersect(first, second, idom) }
      end

      def intersect(first, second, idom)
        while first != second
          first = idom.fetch(first) while @rank.fetch(first) > @rank.fetch(second)
          second = idom.fetch(second) while @rank.fetch(second) > @rank.fetch(first)
        end
        first
      end

      def build_children(idom)
        @children = @reverse_postorder.to_h { |id| [id, []] }
        idom.each { |id, parent| @children.fetch(parent) << id if parent }
        @children.each_value(&:freeze)
      end

      def compute_frontiers
        frontier = @reverse_postorder.to_h { |id| [id, Set.new] }
        @reverse_postorder.each do |id|
          preds = @predecessors.fetch(id)
          next if preds.length < 2

          preds.each do |pred|
            runner = pred
            while runner && runner != @idom.fetch(id)
              frontier.fetch(runner) << id
              runner = @idom.fetch(runner)
            end
          end
        end
        frontier
      end
    end
  end
end
