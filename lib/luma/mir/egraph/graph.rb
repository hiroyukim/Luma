# frozen_string_literal: true

module Luma
  module MIR
    module EGraph
      # e-class。nodesは同値なe-node、parentsはこのclassを子に持つ [e-node, e-class ID]。
      EClass = Struct.new(:nodes, :parents)

      # e-graph本体(設計書6節、R2 egg の rebuilding を参考にした独立実装)。
      # add_* は hashcons で同じe-nodeを共有する。union は即座に併合するだけで、合同閉包は rebuild でまとめて回復する。
      # 走査は明示的worklistで行い、Rubyの再帰を使わない。時間はHost::Clock互換(monotonic_ns)の時計から読む。
      class Graph
        attr_reader :stop_reason, :limits

        def initialize(limits: Limits.new, clock: Host::Clock.new)
          @limits = limits
          @clock = clock
          @started_ns = clock.monotonic_ns
          @union_find = UnionFind.new
          @classes = {}
          @memo = {}
          @pending = []
          @stop_reason = nil
        end

        def node_count = @memo.size

        def class_count = @classes.size

        def congruent? = @pending.empty?

        def find(id) = @union_find.find(id)

        def equivalent?(left, right) = find(left) == find(right)

        def class_nodes(id) = @classes.fetch(find(id)).nodes.dup

        # 代表のe-class IDの一覧(昇順。規則の適用・抽出の走査順を決定的にする)。
        def class_ids = @classes.keys.sort

        def time_exceeded? = @clock.monotonic_ns - @started_ns > @limits.max_time_ns

        # 上限で打ち切ったとき nil を返し、以後の追加も nil。既存e-nodeの参照は上限後も同じIDを返す。
        def add_const(value)
          raise UnsupportedNode, "Int以外の定数は対象外: #{value.inspect}" unless value.is_a?(Integer)

          add_node(ENode.new(op: :const, payload: value, children: [].freeze))
        end

        def add_leaf(value_id)
          add_node(ENode.new(op: :leaf, payload: value_id, children: [].freeze))
        end

        def add_op(operator, left, right)
          raise UnsupportedNode, "e-graphの対象外の演算: #{operator.inspect}" unless BINARY_OPS.include?(operator)

          add_node(ENode.new(op: operator, payload: nil, children: [find(left), find(right)].freeze))
        end

        def union(left, right)
          a = find(left)
          b = find(right)
          return a if a == b

          root = @union_find.union(a, b)
          loser = root == a ? b : a
          merged = @classes.delete(loser)
          target = @classes.fetch(root)
          target.nodes.concat(merged.nodes)
          target.parents.concat(merged.parents)
          @pending << root
          root
        end

        # 合同閉包の回復。同じ演算子・同じ(代表の)子を持つe-nodeのclassを併合し、不動点まで繰り返す。
        # 1回のworklist走査を1反復と数える。
        def rebuild
          iterations = 0
          until @pending.empty?
            return stopped(:time_limit, iterations) if time_exceeded?
            return stopped(:iteration_limit, iterations) if iterations >= @limits.max_iterations

            iterations += 1
            todo = @pending.map { |id| find(id) }.uniq
            @pending = []
            todo.each { |id| repair(id) }
            canonicalize_all(todo)
          end
          Outcome.new(status: :saturated, reason: nil, iterations: iterations)
        end

        # add で打ち切られていれば :stopped、そうでなければ :saturated(rebuild前の暫定状態の報告用)。
        def outcome
          @stop_reason ? stopped(@stop_reason, 0) : Outcome.new(status: :saturated, reason: nil, iterations: 0)
        end

        private

        def stopped(reason, iterations) = Outcome.new(status: :stopped, reason: reason, iterations: iterations)

        def add_node(node)
          return nil if @stop_reason

          if (existing = @memo[node])
            return find(existing)
          end
          return halt(:time_limit) if time_exceeded?
          return halt(:node_limit) if @memo.size >= @limits.max_nodes

          id = @union_find.make_set
          @classes[id] = EClass.new([node], [])
          node.children.each { |child| @classes.fetch(child).parents << [node, id] }
          @memo[node] = id
          id
        end

        def halt(reason)
          @stop_reason = reason
          nil
        end

        def repair(id)
          cls = @classes[find(id)]
          old_parents = cls.parents
          cls.parents = []
          old_parents.each do |node, parent_id|
            @memo.delete(node)
            @memo[node.canonicalize(@union_find)] = find(parent_id)
          end
          fresh = {}
          old_parents.each do |node, parent_id|
            canonical = node.canonicalize(@union_find)
            union(parent_id, fresh[canonical]) if fresh.key?(canonical)
            fresh[canonical] = find(parent_id)
          end
          @classes.fetch(find(id)).parents.concat(fresh.to_a)
        end

        # 代表が変わった子を持つe-nodeを正準形へ直し、重複を除く。repairが全部終わってから行う。
        def canonicalize_all(ids)
          ids.each do |id|
            cls = @classes.fetch(find(id))
            cls.nodes = cls.nodes.map { |node| node.canonicalize(@union_find) }.uniq
          end
        end
      end
    end
  end
end
