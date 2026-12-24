# frozen_string_literal: true

module Luma
  module MIR
    module EGraph
      # 対象外の演算子・値をe-graphへ入れようとした(除算・比較・phi・Call・Int以外の定数など)。実装側の誤用であり、
      # 利用者向けの診断ではない。
      class UnsupportedNode < ArgumentError; end

      # e-node = 演算子 + 子のe-class ID。opは :const / :leaf / :add / :sub / :mul。
      # payloadは :const のInt値、:leaf のSSA値の識別子。子を持つ演算子では nil。
      ENode = Data.define(:op, :payload, :children) do
        def canonicalize(union_find)
          return self if children.empty?

          with(children: children.map { |child| union_find.find(child) })
        end
      end

      BINARY_OPS = %i[add sub mul].freeze
    end
  end
end
