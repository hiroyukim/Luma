# frozen_string_literal: true

module Luma
  module HIR
    # HIRの木の走査(ADR 0048)。HIRのノード(Data)を深さ優先・先行順に渡す。ノードの種類ごとの子の一覧を持たずに、
    # 全フィールドをたどる(IDやSpanはHIRのノードではないので渡さない)。
    module Walk
      module_function

      def each(node, &block)
        case node
        when Array then node.each { |child| each(child, &block) }
        when Data
          block.call(node) if node.class.name.to_s.start_with?("Luma::HIR::")
          node.to_h.each_value { |child| each(child, &block) }
        end
      end

      # node以下に現れるSymbolId(ローカル・関数・束縛)の集合。
      def symbols(node)
        found = Set.new
        collect_symbols(node, found)
        found
      end

      def collect_symbols(node, found)
        case node
        when SymbolId then found << node
        when Array then node.each { |child| collect_symbols(child, found) }
        when Data then node.to_h.each_value { |child| collect_symbols(child, found) }
        end
      end
      private_class_method :collect_symbols
    end

    # 本体の中で、代入より先に読まれるローカル(登録時に値を持っている必要があるもの)を求める(ADR 0048)。評価順(フィールドの並び順)に
    # たどり、「必ず代入済み」の集合を持つ。分岐は両腕の積集合、ループの本体・短絡の右辺は、代入が確実でないので集合に足さない。
    # 同名の外側のローカルが登録時に未代入でも、本体が先に代入してから読むなら、登録時に読まない(写さない)。
    module ExposedReads
      module_function

      def of(body)
        exposed = Set.new
        visit(body, Set.new, exposed)
        exposed
      end

      # nodeを評価した後の「必ず代入済み」の集合を返す。
      def visit(node, assigned, exposed)
        case node
        when LocalGet
          exposed << node.symbol unless assigned.include?(node.symbol)
          assigned
        when BlockCall, DoBlock then visit_closure(node, assigned, exposed)
        when LocalSet then visit(node.value, assigned, exposed) | [node.symbol]
        when If then visit_if(node, assigned, exposed)
        when While
          after = visit(node.condition, assigned, exposed)
          visit(node.body, after.dup, exposed)
          after
        when Logical then visit(node.left, assigned, exposed).tap { |after| visit(node.right, after.dup, exposed) }
        when Case then visit_case(node, assigned, exposed)
        else visit_children(node, assigned, exposed)
        end
      end

      # `block(x)` は、関数型のローカル(閉包)を読み、その後に引数を評価する。doブロックは何度でも・一度も動かないかもしれないので、
      # 本体の代入は外へ出さない(引数は本体の中で代入済み)。
      def visit_closure(node, assigned, exposed)
        if node.is_a?(DoBlock)
          visit(node.body, assigned | node.params, exposed)
          return assigned
        end

        exposed << node.block unless assigned.include?(node.block)
        node.arguments.reduce(assigned) { |current, argument| visit(argument, current, exposed) }
      end

      def visit_if(node, assigned, exposed)
        after = visit(node.condition, assigned, exposed)
        then_set = visit(node.then_branch, after.dup, exposed)
        else_set = node.else_branch ? visit(node.else_branch, after.dup, exposed) : after
        then_set & else_set
      end

      def visit_case(node, assigned, exposed)
        after = visit(node.subject, assigned, exposed)
        arms = node.arms.map { |arm| visit(arm.body, after | arm.bindings.compact, exposed) }
        arms.reduce { |left, right| left & right } || after
      end

      def visit_children(node, assigned, exposed)
        return assigned unless node.is_a?(Data) && node.class.name.to_s.start_with?("Luma::HIR::")

        node.to_h.each_value do |child|
          children = child.is_a?(Array) ? child : [child]
          children.each { |item| assigned = visit(item, assigned, exposed) }
        end
        assigned
      end
    end
  end
end
