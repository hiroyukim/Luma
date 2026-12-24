# frozen_string_literal: true

module Luma
  module MIR
    module EGraph
      # e-class IDの素集合。経路圧縮つきのfindを繰り返しで書き、Rubyの再帰に依存しない。
      class UnionFind
        def initialize
          @parents = []
          @sizes = []
        end

        def make_set
          id = @parents.size
          @parents << id
          @sizes << 1
          id
        end

        def find(id)
          root = id
          root = @parents[root] while @parents[root] != root
          while @parents[id] != root
            id = @parents[id]
            @parents[id] = root
          end
          root
        end

        # 併合して新しい代表を返す。大きい集合の代表を残す。
        def union(left, right)
          a = find(left)
          b = find(right)
          return a if a == b

          a, b = b, a if @sizes[a] < @sizes[b]
          @parents[b] = a
          @sizes[a] += @sizes[b]
          a
        end
      end
    end
  end
end
