# frozen_string_literal: true

module Luma
  class Heap
    # 実行結果などをRubyの値へ戻す。ObjRefはString/Bytes/StructValue/EnumValue/Arrayになる。
    module Materialize
      # 可変Arrayで循環を作れるので、いま展開中のID(再帰の経路上)へ戻る辺は CycleValue にする(ADR 0055)。
      # 経路で判定するので、循環でない共有(同じ参照が2回現れる)は両方とも展開する。
      def materialize(value, path = [])
        return value unless value.is_a?(ObjRef)
        return CycleValue.new if path.include?(value.id)

        object = fetch(value)
        return object.payload if %i[string bytes].include?(object.kind)

        path.push(value.id)
        begin
          materialize_container(object, path)
        ensure
          path.pop
        end
      end

      private

      # Mapは挿入順を保った Ruby の Hash になる(キーは Int・Bool・String)。
      def materialize_map(object, path)
        object.payload.each_value.to_h { |key, value| [materialize(key, path), materialize(value, path)] }
      end

      def materialize_container(object, path)
        return materialize_map(object, path) if object.kind == :map

        elements = object.fields.map { |f| materialize(f, path) }
        case object.kind
        when :array then elements
        when :enum then EnumValue.new(object.payload[0].split("[").first, object.payload[1], elements)
        else StructValue.new(object.payload.split("[").first, elements) # 型引数は実行時の値に持たない(ADR 0130)
        end
      end
    end
  end
end
