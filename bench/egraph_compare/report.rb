# frozen_string_literal: true

module EGraphCompare
  module_function

  # 表の書式。列は空白で区切る(観察用。表示の些細な変更で壊れるテストを増やさない)。
  def format_report(report)
    weights = EG::Extractor::WEIGHTS.map { |name, weight| "#{name} #{weight}" }.join(", ")
    limits = report.limits
    lines = ["重み(仮値): #{weights}",
             "上限: nodes #{limits.max_nodes}, iterations #{limits.max_iterations}, " \
             "time #{limits.max_time_ns / 1_000_000} ms",
             "", table(%w[function before base egraph verdict count(before/base/egraph)], cost_rows(report)),
             "", table(%w[function block nodes rounds applications stop], search_rows(report))]
    "#{lines.join("\n")}\n"
  end

  def cost_rows(report)
    report.rows.map do |r|
      [r.function, r.before_cost, r.base_cost, r.egraph_cost, r.verdict,
       "#{r.before_count}/#{r.base_count}/#{r.egraph_count}"]
    end
  end

  def search_rows(report)
    report.searches.map { |s| [s.function, s.block, s.nodes, s.rounds, s.applications, s.stop_reason] }
  end

  def table(header, rows)
    cells = [header, *rows].map { |row| row.map(&:to_s) }
    widths = header.each_index.map { |i| cells.map { |row| row[i].size }.max }
    cells.map { |row| row.each_with_index.map { |cell, i| cell.ljust(widths[i]) }.join("  ").rstrip }.join("\n")
  end
end
