# frozen_string_literal: true

module Luma
  class Heap
    # オブジェクトの種別ごとの中身の扱い(ADR 0014・0061)。マークが辿る値と、論理バイト数。Heapが使う。
    module Objects
      private

      # マークで辿る値。mapはキーと値の両方(キーの文字列だけが参照元の場合も生かす。ADR 0061)。
      def references(object) = object.kind == :map ? object.payload.each_value.flat_map(&:itself) : object.fields

      def logical_size(object)
        case object.kind
        when :struct, :array, :enum then WORD * object.fields.length
        when :map then WORD * 2 * object.payload.length # キーと値の2語
        else object.payload.bytesize
        end
      end
    end
  end
end
