# frozen_string_literal: true

module Luma
  module MIR
    module EGraph
      MESSAGES = {
        node_limit: "ノード数の上限に達したため探索を終了した",
        iteration_limit: "反復数の上限に達したため探索を終了した",
        time_limit: "時間の上限に達したため探索を終了した"
      }.freeze

      # 探索の結果。status は :saturated(上限に当たらず完了)か :stopped(上限による探索終了)。
      # 打切りは「この先は調べていない」だけを意味し、誤コンパイルではない。reason は :node_limit / :iteration_limit /
      # :time_limit / nil。
      Outcome = Data.define(:status, :reason, :iterations) do
        def saturated? = status == :saturated

        def stopped? = status == :stopped

        def message = reason ? MESSAGES.fetch(reason) : "上限に達せず完了した"
      end
    end
  end
end
