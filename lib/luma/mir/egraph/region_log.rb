# frozen_string_literal: true

module Luma
  module MIR
    module EGraph
      # e-graphの結果を、既存の LogEntry(pass・関数・規則・前後・理由)と同じ書式にする(設計書6節の最適化ログ)。
      class RegionLog
        # 探索のための規則。数が多く読みにくいので、規則ごとに最初の1件を例として件数つきで1つにまとめる。
        EXPLORATORY = %w[comm-add comm-mul assoc-add assoc-mul].freeze

        def initialize(function_name)
          @function_name = function_name
        end

        # 簡約する規則(単位元・零元・自己減算・定数畳み込み)は1件ずつ記録する。
        def applications(report)
          exploring, simplifying = report.applications.partition do |application|
            EXPLORATORY.include?(application.rule)
          end
          summarized = exploring.group_by(&:rule).values.map do |list|
            application_entry(list.first, " [#{list.size} applications; the first is shown]")
          end
          summarized + simplifying.map { |application| application_entry(application, "") }
        end

        # rootごとの、抽出前後の式。変わらないrootは記録しない。
        def extractions(region, report, emission, old_cost)
          originals = original_text(region)
          reason = "region cost #{old_cost} -> #{emission.cost} (#{weights_text}); #{stop_text(report)}"
          region.roots.filter_map do |root|
            next if emission.placed.fetch(root.dest) == [root] && !emission.aliases.key?(root.dest)

            entry("extract", "#{root.dest} = #{originals.fetch(root.dest)}",
                  "#{root.dest} = #{emission.texts.fetch(root.dest)}", reason)
          end
        end

        # 書き換えなかった理由(上限での打切り)。上限に当たらず改善も無いときは、記録しない。
        def search_stopped(reason) = entry("search-stopped", nil, nil, reason)

        def stop_text(report)
          searched = "#{report.applications.size} rule applications in #{report.rounds} rounds"
          "#{report.stop_reason == :saturated ? 'saturated' : MESSAGES.fetch(report.stop_reason)}, #{searched}"
        end

        private

        def application_entry(application, note)
          entry(application.rule, application.before, application.after, "#{application.premise}#{note}")
        end

        def weights_text = Extractor::WEIGHTS.map { |name, weight| "#{name} #{weight}" }.join(", ")

        # 元の式を、領域内の値を展開して表示する(共有は長さの上限で切り詰める)。
        def original_text(region)
          texts = {}
          region.instructions.each do |instruction|
            texts[instruction.dest] = if instruction.is_a?(Const)
                                        instruction.value.to_s
                                      else
                                        operand = ->(value) { texts.fetch(value, value.to_s) }
                                        Terms.op_text(instruction.op, operand.call(instruction.left),
                                                      operand.call(instruction.right))
                                      end
          end
          texts
        end

        def entry(rule, before, after, reason)
          Optimizer::LogEntry.new(pass: "egraph", function: @function_name, rule: rule, before: before, after: after,
                                  reason: reason)
        end
      end
    end
  end
end
