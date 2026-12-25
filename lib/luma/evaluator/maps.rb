# frozen_string_literal: true

module Luma
  class Evaluator
    # Map のメソッド(ADR 0058 決定2、ADR 0061)。Mapは参照で共有される可変のRubyの Hash で、挿入順を保つ。
    # キーは Int・Bool・String(内容で比較。RubyのHashの等しさと同じ)。同じキーへの set は位置を変えず、
    # remove して再び set すると末尾になる。
    module Maps
      private

      # `Map[K, V]()` は空のMap(ADR 0061)。同名の関数は型検査が拒否するので、名前だけで決まる。
      def eval_named_call(node) = node.name == Types::MAP ? {} : eval_call(node)

      def eval_map_method(node, map, args)
        key = args.first
        case node.name
        when "set" then eval_map_set(map, key, args.last)
        when "get" then eval_map_get(map, key)
        when "has" then map.key?(key)
        when "remove" then map.key?(key) && !map.delete(key).nil?
        when "len" then map.length
        else map.keys # keys: 挿入順の新しい配列
        end
      end

      def eval_map_get(map, key)
        return EnumValue.new("Option", "None", []) unless map.key?(key)

        EnumValue.new("Option", "Some", [map[key]])
      end

      def eval_map_set(map, key, value)
        map[key] = value
        UNIT
      end
    end
  end
end
