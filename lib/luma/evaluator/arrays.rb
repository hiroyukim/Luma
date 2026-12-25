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
        return eval_map_method(node, array, args) if array.is_a?(Hash)
        return call_method(node, array, args) unless array.is_a?(Array)

        eval_array_method(node, array, args)
      end

      # `len`・`pop` は ADR 0058 決定1(ADR 0059)。`pop` は空なら trap ではなく None(型引数は実行時の値に無い)。
      def eval_array_method(node, array, args)
        case node.name
        when "len" then array.length
        when "pop" then eval_pop(array)
        when "push" then array.push(args.first) && UNIT
        else
          checked_index(array, args.first, node.span)
          array[args.first] = args.last
          UNIT
        end
      end

      def eval_pop(array)
        array.empty? ? EnumValue.new("Option", "None", []) : EnumValue.new("Option", "Some", [array.pop])
      end

      # 実装のメソッド `value.name(args)`。型検査済みなので、値の型名と名前から実装が一意に決まる(ADR 0026)。
      # 値は先頭の仮引数 `self` として渡す。
      def call_method(node, receiver, args)
        function = @methods.fetch([receiver.type_name, node.name])
        call_function(@functions.fetch(function), [receiver, *args], node.span)
      end

      # [型名, メソッド名] => 下げた関数の名前。曖昧な呼出しは型検査が拒否するので、先頭の実装を使う。
      def method_table(program)
        program.items.grep(AST::ImplDef).each_with_object({}) do |impl, table|
          impl.defs.each do |definition|
            table[[impl.type.name,
                   definition.name]] ||= Interfaces.function_name(impl.type.name, impl.interface, definition.name)
          end
        end
      end

      def checked_index(array, index, span)
        raise Trap.index_out_of_range(span, index, array.length) unless index.between?(0, array.length - 1)
      end
    end
  end
end
