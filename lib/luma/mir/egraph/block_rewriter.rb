# frozen_string_literal: true

module Luma
  module MIR
    module EGraph
      # 1ブロックの純粋Int領域を、e-graphで書き換えて書き戻す(ADR 0031)。
      # 手順: 領域の抽出 → e-graph構築(失敗なら元のまま) → 規則の適用 → rootごとに最小コストの項を抽出 → 命令数の重み付き和が
      # 真に減るときだけ書き戻す。書き戻しは、rootの元の位置に新しい命令列を置き、領域内の他の命令を消す(領域外の命令の順序は
      # 変えない)。同じ値の root は先に定義した値への別名にする(CSE)。
      class BlockRewriter
        Outcome = Data.define(:function, :entries)

        def initialize(limits:, clock:)
          @limits = limits
          @clock = clock
        end

        def rewrite(function, block_id)
          @function = function
          @block = function.blocks.find { |block| block.id == block_id }
          @log = RegionLog.new(function.name)
          region = Region.new(function, @block)
          region.empty? ? unchanged([]) : rewrite_region(region)
        end

        private

        def rewrite_region(region)
          graph = Graph.new(limits: @limits, clock: @clock)
          classes = build(graph, region)
          return unchanged([@log.search_stopped(not_searched(region, graph))]) unless classes

          report = Rewriter.new(graph).saturate
          emission = Emission.new(graph, region, classes, @block, fresh_start).run
          old_cost = region.instructions.sum { |instruction| Emission.weight(instruction) }
          return unchanged(not_improved(report, old_cost, emission)) unless emission && emission.cost < old_cost

          commit(region, report, emission, old_cost)
        end

        def not_searched(region, graph)
          "region of #{region.instructions.size} instructions was not searched: #{MESSAGES.fetch(graph.stop_reason)}"
        end

        def unchanged(entries) = Outcome.new(function: @function, entries: entries)

        def not_improved(report, old_cost, emission)
          return [] if report.stop_reason == :saturated

          [@log.search_stopped("no cheaper term was found (region cost #{old_cost}, best #{emission&.cost || '-'}); " \
                               "#{@log.stop_text(report)}")]
        end

        def commit(region, report, emission, old_cost)
          function = Operands.replace_in(@function.with(blocks: rewritten_blocks(region, emission)), emission.aliases)
          entries = @log.applications(report) + @log.extractions(region, report, emission, old_cost)
          Outcome.new(function: function, entries: entries)
        end

        # rootは新しい命令列に、領域内のそれ以外の命令は削除に置き換える。
        def rewritten_blocks(region, emission)
          dests = region.dests
          instructions = @block.instructions.flat_map do |instruction|
            next emission.placed.fetch(instruction.dest) if emission.placed.key?(instruction.dest)

            dests.include?(instruction.dest) ? [] : [instruction]
          end
          rewritten = Block.new(id: @block.id, instructions: instructions, terminator: @block.terminator)
          @function.blocks.map { |block| block.id == @block.id ? rewritten : block }
        end

        def fresh_start
          @function.blocks.flat_map(&:instructions).filter_map { |instruction| instruction.dest&.index }.max.to_i + 1
        end

        # 領域のe-graphを作る。dest → e-class ID。上限で作れなければnil。
        def build(graph, region)
          classes = {}
          region.instructions.each do |instruction|
            id = instruction_class(graph, instruction, classes)
            return nil unless id

            classes[instruction.dest] = id
          end
          classes
        end

        def instruction_class(graph, instruction, classes)
          return graph.add_const(instruction.value) if instruction.is_a?(Const)

          left = operand_class(graph, instruction.left, classes)
          right = left && operand_class(graph, instruction.right, classes)
          right && graph.add_op(instruction.op, left, right)
        end

        def operand_class(graph, value, classes) = classes.fetch(value) { graph.add_leaf(value) }
      end
    end
  end
end
