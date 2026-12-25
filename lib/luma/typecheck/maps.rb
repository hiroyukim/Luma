# frozen_string_literal: true

module Luma
  class TypeChecker
    # 組込みのジェネリック型 `Map[K, V]`(ADR 0058 決定2、ADR 0061)。型の記法・空の Map の作り方 `Map[K, V]()`・
    # 6つのメソッドを検査する。キーは Int・String・Bool だけ(T069)。値は任意の型。
    module Maps
      # メソッド名 => [引数の型の並び(:key・:value)、結果の型(:option_of_value は Option[値の型]、:keys は Array[キー])]。
      METHODS = {
        "set" => [%i[key value], :Unit], "get" => [%i[key], :option_of_value], "has" => [%i[key], :Bool],
        "remove" => [%i[key], :Bool], "len" => [[], :Int], "keys" => [[], :keys]
      }.freeze

      private

      # 型注釈 `Map[K, V]`。型引数はちょうど2個(T024)。キーの検査は resolve_map_arguments(T069)。
      def resolve_map_type(type_ref)
        unless type_ref.args.length == 2
          fail_at("LUMA-T024", "type 'Map' takes 2 type arguments (key and value), got #{type_ref.args.length}",
                  type_ref.span)
        end
        resolve_map_arguments(type_ref.args, type_ref.span)
      end

      def resolve_map_arguments(arg_refs, _span)
        key = resolve_type(arg_refs.first)
        value = resolve_type(arg_refs.last)
        # 雛形の検査(@validating)では型パラメータが仮の記号なので、キーの検査は具体的な型が決まってから行う。
        unless @validating || Types::MAP_KEY_TYPES.include?(key)
          fail_at("LUMA-T069", "Map key type must be Int, String or Bool, got #{key}", arg_refs.first.span)
        end
        Types.map_of(key, value)
      end

      # `Map[K, V]()`: 空の Map を作る(ADR 0061)。新しい構文は足さず、型引数つきの呼出しの形を使う。
      # 同名の関数は T005 で拒否済みなので、名前だけで決まる。
      def map_constructor?(node) = node.name == Types::MAP

      def check_map_new(node)
        unless node.type_args.length == 2
          fail_at("LUMA-T024", "'Map' takes 2 type arguments (key and value); write Map[K, V](), " \
                               "got #{node.type_args.length}", node.span)
        end
        unless node.arguments.empty?
          fail_at("LUMA-T009", "Map[K, V]() takes no arguments, got #{node.arguments.length}", node.span)
        end
        fail_at("LUMA-T044", "Map[K, V]() does not take a block", node.block.span) if node.block
        TypedNode.new(node, resolve_map_arguments(node.type_args, node.span))
      end

      def check_map_method(node, object)
        params, result = map_method_signature(node, object.type)
        fail_at("LUMA-T044", "method '#{node.name}' does not take a block", node.block.span) if node.block
        args = node.arguments.zip(params).map do |arg, type|
          expect_type(check_expr(arg, type), type, "argument of '#{node.name}'")
        end
        TypedNode.new(node, result, [object, *args])
      end

      # [引数の型, 結果の型]。名前・個数の検査もここ。Option[値の型] はその場で単相化して列挙型表に載せる(`pop` と同じ)。
      def map_method_signature(node, map_type)
        params, result = METHODS[node.name]
        fail_at("LUMA-T002", "undefined method '#{node.name}' for #{map_type}", node.span) unless params
        if node.arguments.length != params.length
          fail_at("LUMA-T009", "method '#{node.name}' takes #{params.length} argument(s), " \
                               "got #{node.arguments.length}", node.span)
        end
        key = Types.map_key(map_type)
        value = Types.map_value(map_type)
        [params.map { |type| type == :key ? key : value }, map_result(result, key, value, node.span)]
      end

      def map_result(result, key, value, span)
        case result
        when :option_of_value then instantiate(@templates.fetch("Option"), [value], span)
        when :keys then Types.array_of(key)
        else result
        end
      end
    end
  end
end
