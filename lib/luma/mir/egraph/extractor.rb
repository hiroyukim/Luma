# frozen_string_literal: true

module Luma
  module MIR
    module EGraph
      # コスト抽出(設計書6節)。e-classごとに、命令数の重み付き和が最小の項を選ぶ。コストは「木としての和」で、同じ部分項の
      # 共有は数えない(共有を数えると抽出が難しくなる。実際の命令数は、書き戻し側で数え直して比べる)。
      # 重みは教材用の仮値(ADR 0031)。実行速度の最適性は主張しない: 乗算を加算より重くしただけの簡単なモデル。
      # 同点は、項の(長さを切り詰めた)表示文字列の辞書順で決める。決定的で、挿入順やe-class IDに依らない。
      # availableを渡すと、その葉だけを使う(定義の前に使えない値を選ばせないため)。
      class Extractor
        WEIGHTS = { const: 1, leaf: 0, add: 1, sub: 1, mul: 2 }.freeze

        Choice = Data.define(:cost, :node, :text)
        Best = Data.define(:cost, :term, :text)

        def initialize(graph, available: nil)
          @graph = graph
          @available = available
          @terms = {}
        end

        def choice(id) = table[@graph.find(id)]

        def best(id)
          chosen = choice(id)
          return nil unless chosen

          Best.new(cost: chosen.cost, term: term_of(@graph.find(id)), text: chosen.text)
        end

        # idの項を作るのに必要なe-classを、子が親より先になる順で返す(重複なし)。明示的なスタックで走査する。
        def plan(id)
          order = []
          seen = {}
          stack = [[@graph.find(id), false]]
          until stack.empty?
            current, expanded = stack.pop
            if expanded
              order << current
            elsif !seen[current]
              seen[current] = true
              stack.push([current, true])
              choice(current).node.children.each { |child| stack.push([@graph.find(child), false]) }
            end
          end
          order
        end

        private

        def term_of(id)
          plan(id).each do |klass|
            next if @terms.key?(klass)

            node = choice(klass).node
            @terms[klass] = case node.op
                            when :const then [:const, node.payload]
                            when :leaf then [:leaf, node.payload]
                            else [node.op, @terms.fetch(node.children[0]), @terms.fetch(node.children[1])]
                            end
          end
          @terms.fetch(id)
        end

        def table = @table ||= compute

        # 子のコストが確定してから親が決まる。変化が無くなるまで繰り返す(葉・定数以外の重みは正なので、循環は選ばれない)。
        def compute
          table = {}
          ids = @graph.class_ids
          loop do
            changed = false
            ids.each do |id|
              @graph.class_nodes(id).each do |node|
                candidate = candidate(node, table)
                next unless candidate && better?(candidate, table[id])

                table[id] = candidate
                changed = true
              end
            end
            return table unless changed
          end
        end

        def better?(candidate, current)
          current.nil? || (candidate.cost <=> current.cost).then do |c|
            c.zero? ? candidate.text < current.text : c.negative?
          end
        end

        def candidate(node, table)
          case node.op
          when :const then Choice.new(cost: WEIGHTS.fetch(:const), node: node, text: node.payload.to_s)
          when :leaf then leaf_choice(node)
          else operation_choice(node, table)
          end
        end

        def leaf_choice(node)
          return nil if @available && !@available.call(node.payload)

          Choice.new(cost: WEIGHTS.fetch(:leaf), node: node, text: node.payload.to_s)
        end

        def operation_choice(node, table)
          children = node.children.map { |child| @graph.find(child) }
          left, right = children.map { |child| table[child] }
          return nil unless left && right

          Choice.new(cost: WEIGHTS.fetch(node.op) + left.cost + right.cost, node: node.with(children: children),
                     text: Terms.op_text(node.op, left.text, right.text))
        end
      end
    end
  end
end
