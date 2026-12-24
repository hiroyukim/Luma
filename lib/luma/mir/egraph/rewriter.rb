# frozen_string_literal: true

module Luma
  module MIR
    module EGraph
      # 書換規則を、飽和または上限まで適用する(設計書6節)。1ラウンド = 全e-nodeに対する一致の収集 → 適用 → rebuild。
      # 一致は、ラウンド開始時の状態から全て集めてから適用する(適用の順序で結果が変わらないようにする)。
      # 上限: ノード数・時間はGraphの上限、ラウンド数は Limits#max_iterations。打切りは「探索を終了した」だけで、
      # 併合済みの等式はどれも正しいので、その時点の結果をそのまま抽出に使ってよい。
      class Rewriter
        # 適用した規則1件。before・afterは、一致した式と置換後の式の表示(最良項で子を表示する)。
        Application = Data.define(:rule, :premise, :before, :after)
        # stop_reason: :saturated / :node_limit / :iteration_limit / :time_limit。
        Report = Data.define(:stop_reason, :rounds, :applications)

        # ラウンド開始時のe-graphの写し。一致の収集中は併合しないので、代表は変わらない。
        class Snapshot
          def initialize(graph)
            @graph = graph
            @nodes = graph.class_ids.to_h do |id|
              [id, graph.class_nodes(id).map { |node| node.with(children: node.children.map { |c| graph.find(c) }) }]
            end
            @consts = @nodes.transform_values { |nodes| nodes.find { |node| node.op == :const }&.payload }
          end

          def ids = @nodes.keys

          def const_of(id) = @consts[@graph.find(id)]

          def nodes_of(id) = @nodes.fetch(@graph.find(id))
        end

        def initialize(graph)
          @graph = graph
        end

        def saturate
          applications = []
          rounds = 0
          loop do
            reason = limit_reason(rounds)
            return report(reason, rounds, applications) if reason

            rounds += 1
            effective, reason = round(applications)
            return report(reason, rounds, applications) if reason
            return report(:saturated, rounds, applications) unless effective
          end
        end

        private

        def report(reason, rounds, applications)
          Report.new(stop_reason: reason, rounds: rounds, applications: applications)
        end

        def limit_reason(rounds)
          return :time_limit if @graph.time_exceeded?

          :iteration_limit if rounds >= @graph.limits.max_iterations
        end

        # [このラウンドで何か併合したか, 打切り理由またはnil]
        def round(applications)
          snapshot = Snapshot.new(@graph)
          names = Extractor.new(@graph)
          prepared = collect(snapshot, names)
          effective = false
          prepared.each do |match, before, after|
            built = build(match.rhs)
            return [effective, @graph.stop_reason] unless built
            next if @graph.equivalent?(match.target, built)

            @graph.union(match.target, built)
            effective = true
            applications << Application.new(rule: match.rule.name, premise: match.rule.premise, before: before,
                                            after: after)
          end
          [effective, rebuild_reason]
        end

        def rebuild_reason
          outcome = @graph.rebuild
          @graph.stop_reason || (outcome.stopped? ? outcome.reason : nil)
        end

        def collect(snapshot, names)
          matches = snapshot.ids.flat_map do |id|
            snapshot.nodes_of(id).flat_map { |node| Rules.matches(id, node, snapshot) }
          end
          matches.map { |match| [match, text(match.lhs, names), text(match.rhs, names)] }
        end

        def text(term, names)
          case term.first
          when :class then names.choice(term[1]).text
          when :const then term[1].to_s
          else Terms.op_text(term.first, text(term[1], names), text(term[2], names))
          end
        end

        # 項からe-nodeを作る。上限で作れなければnil。
        def build(term)
          case term.first
          when :class then @graph.find(term[1])
          when :const then @graph.add_const(term[1])
          else
            left = build(term[1])
            right = left && build(term[2])
            right && @graph.add_op(term.first, left, right)
          end
        end
      end
    end
  end
end
