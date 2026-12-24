# frozen_string_literal: true

module Luma
  module MIR
    module EGraph
      # SSA形式のMIRに対するe-graph最適化(設計書6節 最適化の順序の最後、ADR 0031)。ブロックごとに純粋Int領域を探索し、
      # 命令数の重み付き和が真に減るときだけ書き換える。入力は変えず、新しいProgramと、既存の LogEntry と同じ書式のログを返す。
      # 関数をまたがない。除算・比較・分岐・呼出しを含む領域は扱わない(領域の外の葉になる)。
      class Pass
        # 既定の上限は教材用の仮値。根拠のある調整値ではない(ADR 0031)。
        DEFAULT_LIMITS = Limits.new(max_nodes: 2_000, max_iterations: 8, max_time_ns: 1_000_000_000)

        def initialize(limits: DEFAULT_LIMITS, clock: Host::Clock.new)
          @limits = limits
          @clock = clock
        end

        def run(program)
          log = []
          rewriter = BlockRewriter.new(limits: @limits, clock: @clock)
          functions = program.functions.map { |function| rewrite_function(rewriter, function, log) }
          Optimizer::Result.new(program: Program.new(types: program.types, functions: functions, main: program.main,
                                                     span: program.span), log: log.freeze)
        end

        private

        def rewrite_function(rewriter, function, log)
          function.blocks.map(&:id).reduce(function) do |current, block_id|
            outcome = rewriter.rewrite(current, block_id)
            log.concat(outcome.entries)
            outcome.function
          end
        end
      end
    end
  end
end
