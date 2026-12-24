# frozen_string_literal: true

require_relative "../host/clock"
require_relative "egraph/limits"
require_relative "egraph/enode"
require_relative "egraph/union_find"
require_relative "egraph/outcome"
require_relative "egraph/graph"

module Luma
  module MIR
    # e-graph基盤(設計書6節・12節M9、Issue #28、ADR 0029)。純粋なInt領域(Int定数・SSA値の葉・加算・減算・乗算)だけを
    # 扱う。最適化パイプラインやMIRとは接続しない(書換規則・コスト抽出・CLIは別Issue)。
    module EGraph
    end
  end
end
