# frozen_string_literal: true

module Luma
  class Heap
    # 列挙型の値(ADR 0018)。payload は [型名, コンストラクタ名]、fields は引数の値。構造体と同じく不変。
    module Enums
      def allocate_enum(type_name, variant, fields)
        allocate(:enum, payload: [type_name.dup.freeze, variant.dup.freeze].freeze, fields: fields)
      end

      private

      def materialize_enum(object)
        EnumValue.new(object.payload[0].split("[").first, object.payload[1], object.fields.map { |f| materialize(f) })
      end
    end
  end
end
