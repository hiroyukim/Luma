# frozen_string_literal: true

module Luma
  module MIR
    module EGraph
      # 探索の上限(設計書6節)。超えたら誤コンパイルではなく「探索終了」として理由付きで返す。
      # 既定値は教材用の小さな値で、根拠のある調整値ではない(ADR 0029)。
      class Limits
        attr_reader :max_nodes, :max_iterations, :max_time_ns

        def initialize(max_nodes: 10_000, max_iterations: 1_000, max_time_ns: 1_000_000_000)
          { max_nodes: max_nodes, max_iterations: max_iterations, max_time_ns: max_time_ns }.each do |name, value|
            unless value.is_a?(Integer) && value.positive?
              raise ArgumentError,
                    "#{name} は正の整数でなければならない: #{value.inspect}"
            end
          end
          @max_nodes = max_nodes
          @max_iterations = max_iterations
          @max_time_ns = max_time_ns
        end
      end
    end
  end
end
