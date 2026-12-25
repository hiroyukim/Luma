# frozen_string_literal: true

module Luma
  class Heap
    # Map の操作(ADR 0058 決定2、ADR 0061)。payload は Ruby の Hash で、挿入順を保つ。代表(等しさ)は、String なら内容、
    # Int・Bool なら値そのもの。1つのMapのキーは同じ型なので、異なる型どうしで代表が衝突することはない。
    # 同じキーへの set は位置を変えず、最初のキーのObjRefを残す。remove して再び set すると末尾になる。
    module Maps
      def allocate_map = allocate(:map, payload: {})

      def map_set(ref, key, value)
        table = fetch(ref).payload
        id = map_identity(key)
        entry = table[id]
        table[id] = [entry ? entry.first : key, value]
        nil
      end

      # [キー, 値] か、無ければnil。
      def map_get(ref, key) = fetch(ref).payload[map_identity(key)]

      def map_has?(ref, key) = fetch(ref).payload.key?(map_identity(key))

      # 取り除いた [キー, 値]。無ければnil。
      def map_remove(ref, key) = fetch(ref).payload.delete(map_identity(key))

      def map_length(ref) = fetch(ref).payload.length

      # 挿入順のキーの列(新しい配列)。
      def map_keys(ref) = fetch(ref).payload.each_value.map(&:first)

      private

      def map_identity(key) = key.is_a?(ObjRef) ? string(key) : key
    end
  end
end
