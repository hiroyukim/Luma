# frozen_string_literal: true

module Luma
  class TypeChecker
    # 配列型・リテラル・添字・メソッド呼出しの検査(ADR 0016 第1節、ADR 0017)。
    module Arrays
      # メソッド名 => [引数の型の並び(:element は要素型), 結果の型(:option_of_element は Option[要素型])]。
      # `len`・`pop` は ADR 0058 決定1(ADR 0059)。`pop` は予期できる失敗(空)を値(None)で返す。
      METHODS = {
        "push" => [%i[element], :Unit], "set" => [%i[Int element], :Unit],
        "len" => [[], :Int], "pop" => [[], :option_of_element]
      }.freeze

      private

      def resolve_array_type(type_ref)
        unless type_ref.name == "Array" && type_ref.args.length == 1
          fail_at("LUMA-T024", "type '#{type_ref.name}' does not take #{type_ref.args.length} type argument(s); " \
                               "only Array[T] takes exactly one", type_ref.span)
        end
        Types.array_of(resolve_type(type_ref.args.first))
      end

      def check_array_expr(node, expected = nil)
        case node
        when AST::ArrayLit then check_array_literal(node, expected)
        when AST::Index then check_index(node)
        when AST::MethodCall then check_method_call(node)
        else raise ArgumentError, "unknown AST node: #{node.class}"
        end
      end

      # 明示的なローカル宣言の初期値だけは、宣言の型を使って空配列 `[]` の要素型を決められる(ADR 0017)。
      def check_initial_value(node, declared)
        return check_expr(node, declared) unless node.is_a?(AST::ArrayLit) && node.elements.empty?
        return TypedNode.new(node, declared) if Types.array?(declared)

        fail_at("LUMA-T001", "an empty array cannot initialize a value of type #{declared}", node.span)
      end

      def check_array_literal(node, expected = nil)
        if node.elements.empty?
          fail_at("LUMA-T025", "cannot infer the element type of an empty array; " \
                               "declare it, e.g. `xs: Array[Int] = []`", node.span)
        end
        first = check_expr(node.elements.first, Types.element(expected))
        fail_at("LUMA-T001", "array element has no value", first.span) if first.type == :Never
        rest = node.elements.drop(1).map do |element|
          expect_type(check_expr(element, first.type), first.type, "array element")
        end
        TypedNode.new(node, Types.array_of(first.type), [first, *rest])
      end

      def array_target(node, what)
        typed = check_expr(node)
        return typed if Types.array?(typed.type)

        fail_at("LUMA-T001", "#{what} needs an Array value, got #{typed.type}", node.span)
      end

      def check_index(node)
        reject_type_application_without_call(node)
        object = array_target(node.object, "index")
        index = expect_type(check_expr(node.index), :Int, "array index")
        TypedNode.new(node, Types.element(object.type), [object, index])
      end

      # `f[Int]` の後ろに `(` が無い。関数名に添字は付けられない(型適用は呼出しとして書く。ADR 0016 第1節)。
      def reject_type_application_without_call(node)
        object = node.object
        return unless object.is_a?(AST::Var) && !@vars.key?(object.name)
        return unless @generic_fns.key?(object.name)

        fail_at("LUMA-T045", "'#{object.name}' is a generic function, not an array; type arguments are written as " \
                             "#{object.name}[Type](...)", node.span)
      end

      def check_method_call(node)
        object = check_expr(node.object)
        return check_bounded_call(node, object) if @opaque_bounds&.key?(object.type.to_s) # 境界つきの `T`(ADR 0087)

        return check_impl_call(node, object) if @methods.key?(object.type.to_s) # 実装を持つ型(ADR 0026)

        return check_map_method(node, object) if Types.map?(object.type) # ADR 0058 決定2・0061

        unless Types.array?(object.type)
          fail_at("LUMA-T001", "method '#{node.name}' needs an Array or Map value, got #{object.type}",
                  node.object.span)
        end
        check_array_method(node, object)
      end

      def check_array_method(node, object)
        return check_each(node, object) if node.name == "each"

        params, result = array_method_signature(node, object.type)
        fail_at("LUMA-T044", "method '#{node.name}' does not take a block", node.block.span) if node.block
        args = node.arguments.zip(params).map do |arg, type|
          expect_type(check_expr(arg, type), type, "argument of '#{node.name}'")
        end
        TypedNode.new(node, result, [object, *args])
      end

      # メソッドの [引数の型, 結果の型](:element は配列の要素型)。名前と個数の検査もここで行う。
      # 結果の Option[要素型] は、その時点で単相化して列挙型表に載せる(コード生成が表の添字で参照する)。
      def array_method_signature(node, array_type)
        params, result = METHODS[node.name]
        fail_at("LUMA-T002", "undefined method '#{node.name}' for #{array_type}", node.span) unless params
        if node.arguments.length != params.length
          fail_at("LUMA-T009", "method '#{node.name}' takes #{params.length} argument(s), " \
                               "got #{node.arguments.length}", node.span)
        end
        element = Types.element(array_type)
        result = instantiate(@templates.fetch("Option"), [element], node.span) if result == :option_of_element
        [params.map { |type| type == :element ? element : type }, result]
      end
    end
  end
end
