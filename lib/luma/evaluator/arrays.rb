# frozen_string_literal: true

module Luma
  class Evaluator
    # 配列のリテラル・添字・メソッド呼出しの評価(ADR 0017)。Evaluatorが使う。
    module Arrays
      private

      # 配列は参照で共有される可変のRuby配列。対象・添字・値を左から右に評価してから範囲を検査する(ADR 0017)。
      def eval_array(node)
        case node
        when AST::ArrayLit then node.elements.map { |element| eval_node(element) }
        when AST::Index then eval_index(node)
        when AST::MethodCall then eval_method(node)
        else raise ArgumentError, "unknown AST node: #{node.class}" # 実装バグ。trapにはしない
        end
      end

      def eval_index(node)
        array = eval_node(node.object)
        index = eval_node(node.index)
        checked_index(array, index, node.span)
        array.fetch(index)
      end

      def eval_method(node)
        return eval_each(node) if node.block

        array = eval_node(node.object)
        args = node.arguments.map { |argument| eval_node(argument) }
        if node.name == "push"
          array.push(args.first)
        else
          checked_index(array, args.first, node.span)
          array[args.first] = args.last
        end
        UNIT
      end

      def checked_index(array, index, span)
        raise Trap.index_out_of_range(span, index, array.length) unless index.between?(0, array.length - 1)
      end
    end
  end
end
