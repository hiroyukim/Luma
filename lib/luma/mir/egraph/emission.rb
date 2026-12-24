# frozen_string_literal: true

module Luma
  module MIR
    module EGraph
      # 抽出と命令列の組立て。rootを位置の順に処理し、定義済みのe-classは再利用する(同じ値は先の定義への別名にする)。
      # placed: root dest → その位置に置く命令列。aliases: 別名にするroot dest → 代わりに使う値。texts: root → 抽出した式の表示。
      # cost: 置く命令の重み付き和。
      class Emission
        attr_reader :placed, :aliases, :texts, :cost

        def initialize(graph, region, classes, block, next_index)
          @graph = graph
          @region = region
          @classes = classes
          @positions = block.instructions.each_with_index.to_h { |instruction, index| [instruction.dest, index] }
          @next_index = next_index
          @full = Extractor.new(graph)
          @filtered = {}
          @emitted = {}
          @placed = {}
          @aliases = {}
          @texts = {}
          @cost = 0
        end

        # 抽出できないrootがあればnil(元のまま)。
        def run
          @region.roots.each { |root| return nil unless emit_root(root) }
          self
        end

        def self.weight(instruction) = Extractor::WEIGHTS.fetch(instruction.is_a?(Const) ? :const : instruction.op)

        private

        def emit_root(root)
          klass = @graph.find(@classes.fetch(root.dest))
          extractor = extractor_for(klass, @positions.fetch(root.dest))
          chosen = extractor.choice(klass)
          return nil unless chosen

          @texts[root.dest] = chosen.text
          place(root, klass, @emitted.key?(klass) ? [] : emit_plan(extractor, klass, root))
          chosen
        end

        def place(root, klass, instructions)
          @aliases[root.dest] = @emitted.fetch(klass) unless instructions.any? { |i| i.dest == root.dest }
          @cost += instructions.sum { |instruction| self.class.weight(instruction) }
          @placed[root.dest] = instructions
        end

        def emit_plan(extractor, klass, root)
          extractor.plan(klass).filter_map { |member| emit_member(extractor, member, klass, root) }
        end

        def emit_member(extractor, member, root_class, root)
          return nil if @emitted.key?(member)

          node = extractor.choice(member).node
          if node.op == :leaf
            @emitted[member] = node.payload
            return nil
          end

          dest = member == root_class ? root.dest : fresh
          @emitted[member] = dest
          instruction_for(node, dest, root)
        end

        def instruction_for(node, dest, root)
          if node.op == :const
            Const.new(dest: dest, type: root.type, value: node.payload, span: root.span)
          else
            Binary.new(dest: dest, type: root.type, op: node.op, left: @emitted.fetch(node.children[0]),
                       right: @emitted.fetch(node.children[1]), span: root.span)
          end
        end

        def fresh
          @next_index += 1
          ValueId.new(@next_index - 1)
        end

        # 制約なしの抽出で使う葉が全て位置より前に定義済みなら、それを使う。そうでなければ、使える葉だけで抽出し直す。
        def extractor_for(klass, position)
          return @full if leaves_of(klass).all? { |value| available?(value, position) }

          @filtered[position] ||= Extractor.new(@graph, available: ->(value) { available?(value, position) })
        end

        def leaves_of(klass)
          nodes = @full.plan(klass).map { |member| @full.choice(member).node }
          nodes.select { |node| node.op == :leaf }.map(&:payload)
        end

        # 同じブロックでrootより後に定義される値は、rootの位置では使えない(別ブロックの値は、このブロックを支配する)。
        def available?(value, position)
          index = @positions[value]
          index.nil? || index < position
        end
      end
    end
  end
end
