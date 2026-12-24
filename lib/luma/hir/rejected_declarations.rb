# frozen_string_literal: true

module Luma
  module HIR
    # 型表に載せられない宣言(構造体・列挙型)を、載せ始める前に求める(ADR 0035・0039)。載せ始めてから失敗すると表に半端な型が
    # 残るので、事前に決める。拒否するのは次のもの(HIRが H001 にする):
    # (1) 列挙型を挟まずに自分自身へ戻る構造体(値を作れない)、(2) 範囲外の型(Bytesなど)を含む宣言、(3) それらを含む宣言。
    class RejectedDeclarations
      # structs は {名前 => [[フィールド名, 型の記号], ...]}、enums は {型の記号 => [[コンストラクタ名, [型の記号, ...]], ...]}、
      # builtins は即値・String の型の記号。拒否する宣言の名前の集合を返す。
      def self.find(structs, enums, builtins) = new(structs, enums, builtins).find

      def initialize(structs, enums, builtins)
        @structs = structs
        @builtins = builtins
        @edges = structs.transform_values { |fields| fields.map(&:last) }
        @edges.merge!(enums.transform_values { |variants| variants.flat_map(&:last) })
      end

      def find
        rejected = @structs.keys.select { |name| struct_cycle?(name) }.to_set
        loop do
          more = @edges.reject { |name, types| rejected.include?(name) || supported_all?(types, rejected) }
          return rejected if more.empty?

          rejected.merge(more.keys)
        end
      end

      private

      def supported_all?(types, rejected) = types.none? { |type| unsupported?(type, rejected) }

      def unsupported?(type, rejected)
        return false if @builtins.include?(type)
        return unsupported?(Types.element(type), rejected) if Types.array?(type)

        !@edges.key?(type) || rejected.include?(type)
      end

      # 構造体のフィールド(配列の要素を含む)をたどって、列挙型を通らずに自分へ戻れるか。
      def struct_cycle?(start)
        seen = Set.new
        pending = struct_neighbors(start)
        until pending.empty?
          name = pending.pop
          return true if name == start

          pending.concat(struct_neighbors(name)) if seen.add?(name)
        end
        false
      end

      def struct_neighbors(name)
        @structs.fetch(name).filter_map do |_field, type|
          type = Types.element(type) while Types.array?(type)
          type if @structs.key?(type)
        end
      end
    end
  end
end
