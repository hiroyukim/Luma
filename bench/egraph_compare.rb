# frozen_string_literal: true

# e-graph(M9)と基準最適化(M8)の比較表を作る開発道具(Issue #30、ADR 0037)。
# 使い方: ruby -Ilib bench/egraph_compare.rb FILE [--max-nodes N] [--max-iterations N] [--max-time-ms N]
#                                              [--time [--runs N] [--warmup N]]
# 言語本体(lib/)は変更しない。公開APIだけを使い、基準(Optimizer)と基準+e-graph(Optimizer + EGraph::Pass)の
# 命令数の重み付き和・探索の統計・(任意で)最適化に要する時間を表にする。速度の優劣や最適性は主張しない。
require "luma"
require "luma/mir/egraph"

module EGraphCompare
  M = Luma::MIR
  EG = Luma::MIR::EGraph

  # 1関数の比較。before = SSA構築直後、base = 基準最適化後、egraph = 基準+e-graph後(重み付き和と命令数)。
  Row = Data.define(:function, :before_cost, :base_cost, :egraph_cost, :before_count, :base_count, :egraph_count) do
    # 比較の結果の分類(表の判定列)。小さくなった・同じ・大きくなった(後者は不具合の疑いとして表に出す)。
    def verdict
      return :smaller if egraph_cost < base_cost
      return :larger if egraph_cost > base_cost

      :same
    end
  end

  # 1ブロックの探索の統計。nodesはe-nodeの数、roundsは規則適用ラウンド数、stop_reasonは :saturated か上限の理由。
  Search = Data.define(:function, :block, :nodes, :rounds, :applications, :stop_reason)

  Report = Data.define(:rows, :searches, :log, :limits)

  module_function

  # ソースから、型検査・MIR・SSAまで作る。コンパイルエラーは Luma::CompileError のまま上げる。
  def ssa_of(text, path: "compare.lm")
    source = Luma::SourceFile.new(path: path, text: text)
    ast = Luma::Parser.new(Luma::Lexer.new(source).tokens).parse
    mir = M::Lowering.new.lower(Luma::HIR::Lowering.new.lower(Luma::TypeChecker.new.check(ast)))
    M::Verifier.new.verify(mir)
    M::SSABuilder.new.build(mir)
  end

  def analyze(text, limits: EG::Pass::DEFAULT_LIMITS, clock: Luma::Host::Clock.new)
    ssa = ssa_of(text)
    base = M::Optimizer.new.optimize(ssa)
    egraph = M::Optimizer.new(egraph: EG::Pass.new(limits: limits, clock: clock)).optimize(ssa)
    rows = ssa.functions.map { |function| row(function, base.program, egraph.program) }
    Report.new(rows: rows, searches: searches(base.program, limits, clock), log: egraph.log, limits: limits)
  end

  def row(function, base_program, egraph_program)
    name = function.name
    after_base = base_program.functions.find { |f| f.name == name }
    after_egraph = egraph_program.functions.find { |f| f.name == name }
    Row.new(function: name, before_cost: cost(function), base_cost: cost(after_base), egraph_cost: cost(after_egraph),
            before_count: count(function), base_count: count(after_base), egraph_count: count(after_egraph))
  end

  # 領域(Int定数・加減乗)の命令の重み付き和。重みは EGraph::Extractor::WEIGHTS(ADR 0031。結果を見て変えない)。
  def cost(function)
    function.blocks.flat_map(&:instructions).select { |i| EG::Region.candidate?(i) }.sum { |i| EG::Emission.weight(i) }
  end

  def count(function) = function.blocks.sum { |block| block.instructions.size }
end

require_relative "egraph_compare/searching"
require_relative "egraph_compare/report"
require_relative "egraph_compare/timing"
require_relative "egraph_compare/cli"

exit(EGraphCompare.main(ARGV)) if $PROGRAM_NAME == __FILE__
