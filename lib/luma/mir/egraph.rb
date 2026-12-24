# frozen_string_literal: true

require_relative "../host/clock"
require_relative "egraph/limits"
require_relative "egraph/enode"
require_relative "egraph/union_find"
require_relative "egraph/outcome"
require_relative "egraph/graph"
require_relative "egraph/terms"
require_relative "egraph/rules"
require_relative "egraph/extractor"
require_relative "egraph/rewriter"
require_relative "egraph/region"
require_relative "egraph/region_log"
require_relative "egraph/emission"
require_relative "egraph/block_rewriter"
require_relative "egraph/pass"

module Luma
  module MIR
    # e-graph(設計書6節・12節M9、Issue #28・#29、ADR 0029・0031)。純粋なInt領域(Int定数・SSA値の葉・加算・減算・乗算)だけを
    # 扱う。基盤(Graph)、書換規則(Rules・Rewriter)、コスト抽出(Extractor)、SSAとの往復(Region・BlockRewriter・Pass)。
    # Optimizer へは `Optimizer.new(egraph: EGraph::Pass.new)` で接続する。
    module EGraph
    end
  end
end
