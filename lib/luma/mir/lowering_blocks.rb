# frozen_string_literal: true

module Luma
  module MIR
    class Lowering
      # 構築中のブロック。predsは、このブロックへ飛んでくる辺の数(0なら到達不能)。
      class Draft
        attr_reader :id, :instructions
        attr_accessor :terminator, :preds

        def initialize(id)
          @id = id
          @instructions = []
          @preds = 0
        end
      end

      # ブロックの構築(作成・開始・終端・番号の振り直し)。Loweringが使う(状態はLoweringが持つ)。
      module Blocks
        private

        def new_block = Draft.new(BlockId.new(@drafts.length)).tap { |block| @drafts << block }

        # blockから始める。どこからも飛んでこないなら、以降の命令は捨てる(@currentはnil)。
        def start(block)
          @current = block.preds.zero? ? nil : block
          @live << block if @current
        end

        def finish(terminator)
          return unless @current

          @current.terminator = terminator
          terminator.successors.each { |id| @drafts.fetch(id.index).preds += 1 }
          @current = nil
        end

        # 死んだ位置では値のIDを消費しない(番号が飛ばないように)。
        def new_value = @current ? ValueId.new((@value_count += 1) - 1) : ValueId.new(-1)

        def new_temp(type)
          symbol = SymbolId.new(@next_symbol)
          @next_symbol += 1
          @locals << HIR::Local.new(symbol: symbol, name: "%t#{symbol.index}", type: type, temp: true)
          symbol
        end

        # 死んだ位置(@currentがnil)では何も積まない。
        def push(instruction) = @current&.instructions&.push(instruction)

        def jump(target, span) = finish(Jump.new(target: target.id, span: span))

        def branch(condition, then_block, else_block, span)
          finish(Branch.new(condition: condition, then_target: then_block.id, else_target: else_block.id, span: span))
        end

        # 作ったブロックのうち到達できたものを、作った順に0から振り直す(IDに欠番を作らない)。
        def renumber(drafts)
          ids = drafts.each_with_index.to_h { |draft, i| [draft.id, BlockId.new(i)] }
          drafts.map do |draft|
            Block.new(id: ids.fetch(draft.id), instructions: draft.instructions.freeze,
                      terminator: retarget(draft.terminator, ids))
          end
        end

        def retarget(terminator, ids)
          case terminator
          when Jump then terminator.with(target: ids.fetch(terminator.target))
          when Branch then terminator.with(then_target: ids.fetch(terminator.then_target),
                                           else_target: ids.fetch(terminator.else_target))
          else terminator
          end
        end
      end
    end
  end
end
