# frozen_string_literal: true

module EGraphCompare
  module_function

  # 基準最適化後のMIR(Pass が受け取るもの)の各ブロックに、同じ手順(領域→e-graph→規則の適用)を行い、統計を取る。
  # BlockRewriter の非公開の構築手順と同じ内容の写し。結果の書き戻しは行わない(書き戻しは Pass が行う)。
  def searches(program, limits, clock)
    program.functions.flat_map do |function|
      function.blocks.filter_map do |block|
        region = EG::Region.new(function, block)
        region.empty? ? nil : search(function.name, block.id, region, limits, clock)
      end
    end
  end

  def search(function_name, block_id, region, limits, clock)
    graph = EG::Graph.new(limits: limits, clock: clock)
    unless build(graph, region)
      return Search.new(function: function_name, block: block_id, nodes: graph.node_count, rounds: 0,
                        applications: 0, stop_reason: graph.stop_reason)
    end

    report = EG::Rewriter.new(graph).saturate
    Search.new(function: function_name, block: block_id, nodes: graph.node_count, rounds: report.rounds,
               applications: report.applications.size, stop_reason: report.stop_reason)
  end

  # 領域のe-graphを作る。dest → e-class ID。上限で作れなければnil。
  def build(graph, region)
    classes = {}
    region.instructions.each do |instruction|
      id = instruction_class(graph, instruction, classes)
      return nil unless id

      classes[instruction.dest] = id
    end
    classes
  end

  def instruction_class(graph, instruction, classes)
    return graph.add_const(instruction.value) if instruction.is_a?(M::Const)

    left = classes.fetch(instruction.left) { graph.add_leaf(instruction.left) }
    right = left && classes.fetch(instruction.right) { graph.add_leaf(instruction.right) }
    right && graph.add_op(instruction.op, left, right)
  end
end
