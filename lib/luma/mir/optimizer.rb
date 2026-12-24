# frozen_string_literal: true

require_relative "egraph"
require_relative "optimizer/log"
require_relative "optimizer/effects"
require_relative "optimizer/const_fold"
require_relative "optimizer/unreachable_blocks"
require_relative "optimizer/merge_blocks"
require_relative "optimizer/copy_propagation"
require_relative "optimizer/dead_code"

module Luma
  module MIR
    # SSA形式のMIRの基本最適化(設計書6節、ADR 0028 第6〜7節)。順序は
    # 定数畳み込み → 到達不能ブロック削除 → (ブロック併合) → コピー伝播 → 不要計算削除。これを、変化が無くなるまで
    # (最大 max_rounds 回。燃料)繰り返す。各ラウンドの後にSSA検証器を通す。入力は変えず、新しいProgramとログを返す。
    # 最適化は値だけでなく評価順・副作用・trapを保存する: div/remと呼出しは、結果が未使用でも消さない。
    class Optimizer
      Result = Data.define(:program, :log)

      PASSES = [ConstFold, UnreachableBlocks, MergeBlocks, CopyPropagation, DeadCode].freeze

      # egraph: EGraph::Pass(または nil)。渡すと、基本最適化の後にe-graphを1回走らせ、結果を基本最適化にもう一度通す(ADR 0031)。
      def initialize(max_rounds: 10, egraph: nil)
        @max_rounds = max_rounds
        @egraph = egraph
      end

      def optimize(program)
        first = run_baseline(program)
        return first unless @egraph

        staged = @egraph.run(first.program)
        Verifier.new.verify(staged.program)
        last = run_baseline(staged.program)
        Result.new(program: last.program, log: (first.log + staged.log + last.log).freeze)
      end

      private

      def run_baseline(program)
        raise ArgumentError, "the optimizer needs SSA form" unless program.functions.all? { |f| f.form == :ssa }

        Verifier.new.verify(program)
        log = []
        current = program
        @max_rounds.times do
          updated = round(current, log)
          Verifier.new.verify(updated)
          return Result.new(program: updated, log: log.freeze) if updated == current

          current = updated
        end
        log << round_limit_entry
        Result.new(program: current, log: log.freeze)
      end

      def round(program, log)
        functions = program.functions.map do |function|
          PASSES.reduce(function) do |current, pass|
            pass.new(Context.new(types: program.types, function: current, log: log)).run(current)
          end
        end
        Program.new(types: program.types, functions: functions, main: program.main, span: program.span)
      end

      def round_limit_entry
        LogEntry.new(pass: "optimizer", function: "-", rule: "round-limit", before: nil, after: nil,
                     reason: "stopped after #{@max_rounds} rounds; there may be more to optimize")
      end
    end
  end
end
