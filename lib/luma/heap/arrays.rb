# frozen_string_literal: true

module Luma
  class Heap
    # 配列オブジェクトの操作(ADR 0017)。配列の要素は同じオブジェクトの fields を書き換える(他の種別は不変)。
    # 範囲の検査は呼出し側(VM)が行う。割当てはHeap#allocateを通る。
    module Arrays
      def allocate_array(elements) = allocate(:array, fields: elements)

      def array_push(ref, value) = fetch(ref).fields.push(value)

      def array_pop(ref) = fetch(ref).fields.pop

      def array_set(ref, index, value)
        fetch(ref).fields[index] = value
      end

      # 構造体は不変なので言語からは使わない。循環のテストと凍結したままの置換(配列は array_set で同じオブジェクトを書き換える)。
      def write_field(ref, index, value)
        object = fetch(ref)
        object.fields = object.fields.dup.tap { |f| f[index] = value }.freeze
      end
    end
  end
end
