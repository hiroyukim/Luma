# frozen_string_literal: true

module Luma
  module MIR
    module EGraph
      # 書換規則(設計書6節、ADR 0031)。小さな固定集合で、各規則に名前と前提を持たせる。
      # 全て任意精度Intの + - * で成り立つ等式で、評価順・副作用・trapに関わらない(領域は純粋で、trapする演算を含まない)。
      module Rules
        Rule = Data.define(:name, :premise)

        # 規則の一致。lhs・rhsは項で、[:class, e-class ID] を部分項に持てる。rhsを構築して targetのclassと併合する。
        Match = Data.define(:rule, :target, :lhs, :rhs)

        ALL = [
          Rule.new("comm-add", "a + b = b + a(整数の加算は可換)"),
          Rule.new("comm-mul", "a * b = b * a(整数の乗算は可換)"),
          Rule.new("assoc-add", "(a + b) + c = a + (b + c)(整数の加算は結合的。任意精度でオーバーフローしない)"),
          Rule.new("assoc-mul", "(a * b) * c = a * (b * c)(整数の乗算は結合的。任意精度でオーバーフローしない)"),
          Rule.new("add-zero", "右辺が定数0: a + 0 = a(加法の単位元)"),
          Rule.new("sub-zero", "右辺が定数0: a - 0 = a"),
          Rule.new("mul-one", "右辺が定数1: a * 1 = a(乗法の単位元)"),
          Rule.new("mul-zero", "片方が定数0: a * 0 = 0(零元。aは純粋で、捨ててもtrapも副作用も変わらない)"),
          Rule.new("sub-self", "両辺が同じe-class: a - a = 0"),
          Rule.new("fold-add", "両辺が定数: c1 + c2 を計算した定数に置き換える"),
          Rule.new("fold-sub", "両辺が定数: c1 - c2 を計算した定数に置き換える"),
          Rule.new("fold-mul", "両辺が定数: c1 * c2 を計算した定数に置き換える")
        ].freeze

        BY_NAME = ALL.to_h { |rule| [rule.name, rule] }.freeze
        FOLD = { add: :+, sub: :-, mul: :* }.freeze

        module_function

        # nodeがe-class idに属するとき、適用できる一致を返す。snapshotは const_of(id) と nodes_of(id) に答える。
        def matches(id, node, snapshot)
          return [] unless BINARY_OPS.include?(node.op)

          left, right = node.children
          list = []
          emit = ->(name, lhs, rhs) { list << Match.new(rule: BY_NAME.fetch(name), target: id, lhs: lhs, rhs: rhs) }
          shape = { op: node.op, left: left, right: right }
          fold(shape, snapshot, emit)
          send(:"#{node.op}_rules", shape, snapshot, emit)
          list
        end

        def cls(id) = [:class, id]

        def fold(shape, snapshot, emit)
          l = snapshot.const_of(shape[:left])
          r = snapshot.const_of(shape[:right])
          return unless l && r

          emit.call("fold-#{shape[:op]}", [shape[:op], cls(shape[:left]), cls(shape[:right])],
                    [:const, l.public_send(FOLD.fetch(shape[:op]), r)])
        end

        def add_rules(shape, snapshot, emit)
          left = shape[:left]
          right = shape[:right]
          emit.call("comm-add", [:add, cls(left), cls(right)], [:add, cls(right), cls(left)])
          emit.call("add-zero", [:add, cls(left), cls(right)], cls(left)) if snapshot.const_of(right)&.zero?
          associate(:add, shape, snapshot, emit)
        end

        def mul_rules(shape, snapshot, emit)
          left = shape[:left]
          right = shape[:right]
          emit.call("comm-mul", [:mul, cls(left), cls(right)], [:mul, cls(right), cls(left)])
          emit.call("mul-one", [:mul, cls(left), cls(right)], cls(left)) if snapshot.const_of(right) == 1
          if snapshot.const_of(right)&.zero? || snapshot.const_of(left)&.zero?
            emit.call("mul-zero", [:mul, cls(left), cls(right)], [:const, 0])
          end
          associate(:mul, shape, snapshot, emit)
        end

        def sub_rules(shape, snapshot, emit)
          left = shape[:left]
          right = shape[:right]
          emit.call("sub-zero", [:sub, cls(left), cls(right)], cls(left)) if snapshot.const_of(right)&.zero?
          emit.call("sub-self", [:sub, cls(left), cls(right)], [:const, 0]) if left == right
        end

        # (a op b) op c = a op (b op c)。左の子のe-classにある、同じ演算のe-nodeごとに1件。
        def associate(operator, shape, snapshot, emit)
          right = shape[:right]
          snapshot.nodes_of(shape[:left]).each do |inner|
            next unless inner.op == operator

            a, b = inner.children
            emit.call("assoc-#{operator}", [operator, [operator, cls(a), cls(b)], cls(right)],
                      [operator, cls(a), [operator, cls(b), cls(right)]])
          end
        end
      end
    end
  end
end
