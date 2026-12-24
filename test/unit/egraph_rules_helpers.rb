# frozen_string_literal: true

require_relative "egraph_helpers"

# e-graph書換規則・抽出のテスト補助。項は [:const, n] / [:leaf, 名前] / [:add|:sub|:mul, 左, 右]。
module EGraphRulesHelpers
  include EGraphHelpers

  def const(value) = [:const, value]

  def leaf(name) = [:leaf, name]

  def add(left, right) = [:add, left, right]

  def sub(left, right) = [:sub, left, right]

  def mul(left, right) = [:mul, left, right]

  def insert(graph, term)
    case term.first
    when :const then graph.add_const(term[1])
    when :leaf then graph.add_leaf(term[1])
    else graph.add_op(term.first, insert(graph, term[1]), insert(graph, term[2]))
    end
  end

  # 項を入れて飽和まで書き換え、[graph, 項のclass, report] を返す。
  def saturated(term, limits: EG::Limits.new)
    g = graph(limits)
    id = insert(g, term)
    report = EG::Rewriter.new(g).saturate
    [g, id, report]
  end

  def equivalent_after_rewrite?(left, right, limits: EG::Limits.new)
    g = graph(limits)
    a = insert(g, left)
    b = insert(g, right)
    EG::Rewriter.new(g).saturate
    g.equivalent?(a, b)
  end

  def best_of(term, **)
    g, id, = saturated(term, **)
    EG::Extractor.new(g).best(id)
  end
end
