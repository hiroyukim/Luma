# frozen_string_literal: true

# Issue #77(SH3: 構造体・列挙型・case/in・Option/Result・try のコンパイル)の差分テストで使う入力。C0 の `build`(.lbc のバイト列・診断・
# 終了コード)を基準に C1 と比べる。根拠: docs/spec/self_hosting.md 3節・4節・7節 SH3・8節、ADR 0013(構造体)・0016・0018・0019(列挙型・
# case/in・Option/Result・try)・0079(構造体は不変。書込みなし)・0099 を除く ADR 0088・0093〜0096・0100、
# lib/luma/typecheck/{structs,enums,cases,patterns,try,generics,instantiation,inference}.rb(型検査の規則)、
# lib/luma/compiler/{structs,enums}.rb(命令)。
# 診断の code の期待値(ERRORS の第2要素)は、C0 の出力をなぞるだけにしないため、C0 の規則(上のファイル)から手で固定している。
# Lumaのソースは `<<~'LUMA'`(Ruby の補間・エスケープを使わない)か `<<~LUMA`(補間のないもの)で、書いたとおりに置く。
require_relative "diff_sh3_collections_inputs"

module DiffSh3StructEnumInputs # rubocop:disable Metrics/ModuleLength -- 行数の大半は、検査対象のLumaソースの表(データ)
  # 範囲内で C0 が受理し、警告も出さない入力(名前 => ソース)。.lbc がバイト一致し、stderr は空。
  VALID = {
    # --- 構造体(ADR 0013・0079) ---
    "st_basic_new_and_field" => <<~LUMA,
      struct P
        x: Int
        y: Int
      end
      def main: Int
        p = P.new(x: 3, y: 4)
        p.x * 10 + p.y
      end
    LUMA
    "st_nested_and_passed_around" => <<~LUMA,
      struct P
        x: Int
        y: Int
      end
      struct Line
        a: P
        b: P
      end
      def mk(x: Int, y: Int): P
        P.new(x: x, y: y)
      end
      def len2(l: Line): Int
        (l.b.x - l.a.x) * (l.b.x - l.a.x) + (l.b.y - l.a.y) * (l.b.y - l.a.y)
      end
      def main: Int
        len2(Line.new(a: mk(0, 0), b: mk(3, 4)))
      end
    LUMA
    "st_field_types_and_table_order" => <<~LUMA,
      struct Rec
        name: String
        ok: Bool
        data: Bytes
        xs: Array[Int]
        m: Map[String, Int]
        u: Unit
      end
      struct Wrapper
        r: Rec
        n: Int
      end
      def main: Int
        r = Rec.new(name: "n", ok: true, data: to_bytes("ab"), xs: [1, 2], m: Map[String, Int](), u: ())
        w = Wrapper.new(r: r, n: 7)
        bytesize(w.r.name) + byte_length(w.r.data) + w.r.xs.len() + w.r.m.len() + w.n
      end
    LUMA
    "st_defined_after_use_and_forward_reference" => <<~LUMA,
      def total(a: A): Int
        a.b.n + a.k
      end
      def main: Int
        total(A.new(b: B.new(n: 5), k: 2))
      end
      struct A
        b: B
        k: Int
      end
      struct B
        n: Int
      end
    LUMA
    "st_arguments_evaluated_left_to_right" => <<~LUMA,
      struct Pair
        a: Int
        b: Int
      end
      def tick(log: Array[Int], n: Int): Int
        log.push(n)
        n
      end
      def main: Int
        log: Array[Int] = []
        p = Pair.new(a: tick(log, 1), b: tick(log, 2))
        log[0] * 100 + log[1] * 10 + p.a + p.b
      end
    LUMA
    "st_in_array_and_reassigned" => <<~LUMA,
      struct P
        x: Int
      end
      def main: Int
        ps = [P.new(x: 1)]
        ps.push(P.new(x: 2))
        p = ps[0]
        p = ps[1]
        p.x + ps.len()
      end
    LUMA
    "st_field_read_in_conditions" => <<~LUMA,
      struct Cfg
        on: Bool
        n: Int
      end
      def pick(c: Cfg): Int
        if c.on && c.n > 2
          c.n
        else
          0 - 1
        end
      end
      def main: Int
        pick(Cfg.new(on: true, n: 5)) + pick(Cfg.new(on: false, n: 5))
      end
    LUMA
    "st_two_structs_table_order" => <<~LUMA,
      struct Second
        y: Int
      end
      struct First
        x: Int
      end
      def main: Int
        First.new(x: 1).x + Second.new(y: 2).y
      end
    LUMA
    # --- 列挙型・case/in(ADR 0016・0018) ---
    "en_unit_variants" => <<~LUMA,
      enum Color
        Red
        Green
        Blue
      end
      def code(c: Color): Int
        case c
        in Red
          1
        in Green
          2
        in Blue
          3
        end
      end
      def main: Int
        code(Red) * 100 + code(Green) * 10 + code(Blue)
      end
    LUMA
    "en_payload_and_binding" => <<~LUMA,
      enum Shape
        Circle(Int)
        Rect(Int, Int)
        Empty
      end
      def area(s: Shape): Int
        case s
        in Circle(r)
          3 * r * r
        in Rect(w, h)
          w * h
        in Empty
          0
        end
      end
      def main: Int
        area(Circle(2)) + area(Rect(3, 4)) + area(Empty)
      end
    LUMA
    "en_recursive_list" => <<~LUMA,
      enum List
        Nil
        Cons(Int, List)
      end
      def sum(l: List): Int
        case l
        in Nil
          0
        in Cons(head, tail)
          head + sum(tail)
        end
      end
      def main: Int
        sum(Cons(1, Cons(2, Cons(3, Nil))))
      end
    LUMA
    "en_two_wildcards_in_one_pattern" => <<~LUMA,
      enum Op
        Pair(Int, Int)
        One(Int)
      end
      def f(o: Op): Int
        case o
        in Pair(_, _)
          1
        in One(_)
          2
        end
      end
      def main: Int
        f(Pair(3, 4)) + f(One(5))
      end
    LUMA
    "en_else_arm_and_wildcard" => <<~LUMA,
      enum Op
        Add(Int, Int)
        Neg(Int)
        Zero
      end
      def eval(o: Op): Int
        case o
        in Add(a, _)
          a
        in Neg(_)
          0 - 1
        else
          9
        end
      end
      def main: Int
        eval(Add(5, 6)) + eval(Neg(2)) + eval(Zero)
      end
    LUMA
    "en_case_as_statement_then_value" => <<~LUMA,
      enum T
        A
        B(Int)
      end
      def main: Int
        n = 0
        case B(4)
        in A
          n = 1
        in B(k)
          n = k
        end
        n + 1
      end
    LUMA
    "en_arm_returns_early" => <<~LUMA,
      enum T
        A
        B(Int)
      end
      def f(t: T): Int
        v = case t
        in A
          return 100
        in B(k)
          k
        end
        v + 1
      end
      def main: Int
        f(A) + f(B(2))
      end
    LUMA
    "en_nested_case_and_struct_payload" => <<~LUMA,
      struct Pt
        x: Int
        y: Int
      end
      enum Msg
        Move(Pt)
        Quit
      end
      enum Wrap
        Some2(Msg)
        None2
      end
      def go(w: Wrap): Int
        case w
        in Some2(m)
          case m
          in Move(p)
            p.x + p.y
          in Quit
            0 - 5
          end
        in None2
          0
        end
      end
      def main: Int
        go(Some2(Move(Pt.new(x: 3, y: 4)))) + go(Some2(Quit)) + go(None2)
      end
    LUMA
    "en_in_struct_field_and_array" => <<~LUMA,
      enum K
        One
        Two
      end
      struct Item
        k: K
        n: Int
      end
      def weight(i: Item): Int
        case i.k
        in One
          i.n
        in Two
          i.n * 2
        end
      end
      def main: Int
        items = [Item.new(k: One, n: 3), Item.new(k: Two, n: 4)]
        weight(items[0]) + weight(items[1])
      end
    LUMA
    "en_constructors_two_enums_table_order" => <<~LUMA,
      enum B2
        Y(Int)
      end
      enum A2
        X(B2)
      end
      def main: Int
        case X(Y(7))
        in X(b)
          case b
          in Y(n)
            n
          end
        end
      end
    LUMA
    "en_binding_hides_nothing_when_scoped" => <<~LUMA,
      enum T
        A(Int)
        B
      end
      def main: Int
        x = 10
        r = case A(3)
        in A(k)
          k + 1
        in B
          0
        end
        x + r
      end
    LUMA
    "en_in_map_value" => <<~LUMA,
      enum Level
        Low
        High
      end
      def main: Int
        m = Map[String, Level]()
        m.set("a", High)
        case m.get("a")
        in Some(l)
          case l
          in Low
            1
          in High
            2
          end
        in None
          0
        end
      end
    LUMA
    # --- Option・Result(ADR 0019) ---
    "op_annotation_some_none" => <<~LUMA,
      def pick(n: Int): Option[Int]
        if n > 0
          Some(n)
        else
          None
        end
      end
      def main: Int
        x: Option[Int] = Some(4)
        y: Option[Int] = None
        a = case x
        in Some(v)
          v
        in None
          0
        end
        b = case y
        in Some(v)
          v
        in None
          0 - 1
        end
        a + b + case pick(3)
        in Some(v)
          v
        in None
          0
        end
      end
    LUMA
    "op_result_ok_err" => <<~LUMA,
      def div(a: Int, b: Int): Result[Int, String]
        if b == 0
          Err("div0")
        else
          Ok(a / b)
        end
      end
      def show(r: Result[Int, String]): Int
        case r
        in Ok(v)
          v
        in Err(e)
          0 - bytesize(e)
        end
      end
      def main: Int
        show(div(8, 2)) * 10 + show(div(1, 0))
      end
    LUMA
    "op_try_chain_and_early_err" => <<~'LUMA',
      def half(n: Int): Result[Int, String]
        if n % 2 == 0
          Ok(n / 2)
        else
          Err("odd#{n}")
        end
      end
      def quarter(n: Int): Result[Int, String]
        h = try(half(n))
        q = try(half(h))
        Ok(q)
      end
      def show(r: Result[Int, String]): Int
        case r
        in Ok(v)
          v
        in Err(e)
          0 - bytesize(e)
        end
      end
      def main: Int
        show(quarter(12)) * 100 + show(quarter(6)) * 10 + show(quarter(3))
      end
    LUMA
    "op_try_in_the_middle_of_an_expression" => <<~LUMA,
      def f(n: Int): Result[Int, String]
        if n > 0
          Ok(n)
        else
          Err("neg")
        end
      end
      def g(n: Int): Result[Int, String]
        Ok(1 + try(f(n)) * 10 + try(f(n + 1)))
      end
      def main: Int
        case g(2)
        in Ok(v)
          v
        in Err(_)
          0
        end + case g(0 - 5)
        in Ok(v)
          v
        in Err(_)
          1000
        end
      end
    LUMA
    "op_try_different_ok_types_same_error" => <<~LUMA,
      def a(n: Int): Result[Int, String]
        Ok(n)
      end
      def b(s: String): Result[String, String]
        Ok(s)
      end
      def c: Result[Bool, String]
        n = try(a(3))
        s = try(b("xy"))
        Ok(n == bytesize(s) + 1)
      end
      def main: Int
        case c()
        in Ok(flag)
          if flag
            1
          else
            0
          end
        in Err(_)
          2
        end
      end
    LUMA
    "op_inferred_from_arguments" => <<~LUMA,
      def main: Int
        a = Some(5)
        b = Some("x")
        c: Result[Int, String] = Ok(1)
        case a
        in Some(n)
          n + bytesize("x")
        in None
          0
        end
      end
    LUMA
    "op_nested_generics_table_order" => <<~LUMA,
      def main: Int
        a: Option[Option[Int]] = Some(Some(1))
        r: Result[Option[Int], String] = Ok(None)
        x = case a
        in Some(inner)
          case inner
          in Some(v)
            v
          in None
            0
          end
        in None
          0 - 1
        end
        y = case r
        in Ok(o)
          case o
          in Some(_)
            1
          in None
            2
          end
        in Err(_)
          3
        end
        x * 10 + y
      end
    LUMA
    "op_pop_get_with_cases" => <<~LUMA,
      def main: Int
        xs = [4, 5]
        m = Map[String, Int]()
        m.set("k", 6)
        a = case xs.pop()
        in Some(v)
          v
        in None
          0
        end
        b = case m.get("k")
        in Some(v)
          v
        in None
          0
        end
        c = case m.get("z")
        in Some(v)
          v
        in None
          100
        end
        a + b + c + xs.len()
      end
    LUMA
    "op_enum_payload_with_option_table_order" => <<~LUMA,
      enum Holder
        H(Option[Int])
        G(Result[Bool, String])
      end
      struct S
        o: Option[String]
      end
      def main: Int
        h = H(Some(2))
        s = S.new(o: None)
        case h
        in H(o)
          case o
          in Some(n)
            n
          in None
            0
          end
        in G(_)
          5
        end
      end
    LUMA
    "op_struct_with_result_field_and_main_unit" => <<~LUMA,
      struct Out
        r: Result[Int, String]
      end
      def run(o: Out): Int
        case o.r
        in Ok(v)
          v
        in Err(_)
          0
        end
      end
      def main: Int
        run(Out.new(r: Ok(41))) + 1
      end
    LUMA
    "op_option_in_array_and_return_in_loop" => <<~LUMA,
      def find(xs: Array[Int], target: Int): Option[Int]
        i = 0
        while i < xs.len()
          if xs[i] == target
            return Some(i)
          end
          i = i + 1
        end
        None
      end
      def main: Int
        case find([5, 6, 7], 7)
        in Some(i)
          i
        in None
          0 - 1
        end
      end
    LUMA
    "en_binary_tree_recursion" => <<~LUMA,
      enum Tree
        Leaf(Int)
        Node(Tree, Tree)
      end
      def sum(t: Tree): Int
        case t
        in Leaf(n)
          n
        in Node(l, r)
          sum(l) + sum(r)
        end
      end
      def main: Int
        sum(Node(Node(Leaf(1), Leaf(2)), Leaf(3)))
      end
    LUMA
    "st_declared_but_only_in_signature" => <<~LUMA,
      struct P
        x: Int
      end
      def f(p: P): Int
        0
      end
      def main: Int
        1
      end
    LUMA
    "en_declared_but_only_in_signature" => <<~LUMA,
      enum Color
        Red
        Green
      end
      def f(c: Color, o: Option[Int]): Int
        0
      end
      def main: Int
        1
      end
    LUMA
    "op_expected_type_hints" => <<~LUMA,
      struct Box
        o: Option[Int]
      end
      def keep(x: Option[Int]): Option[Int]
        x
      end
      def early(n: Int): Option[Int]
        if n > 5
          return None
        end
        Some(n)
      end
      def pick(c: Bool): Option[Int]
        if c
          Some(1)
        else
          None
        end
      end
      def pick_then_none(c: Bool): Option[Int]
        if c
          None
        else
          Some(1)
        end
      end
      def count(o: Option[Int]): Int
        case o
        in Some(v)
          v
        in None
          100
        end
      end
      def main: Int
        x: Option[Int] = Some(1)
        x = None
        xs: Array[Option[Int]] = [None, Some(2)]
        xs.push(None)
        b = Box.new(o: None)
        count(x) + count(keep(None)) + count(early(9)) + count(pick(false)) + count(pick_then_none(true)) + count(b.o) + xs.len()
      end
    LUMA
    "main_returns_result_with_user_error_struct" => <<~LUMA
      struct Error
        message: String
      end
      def main: Result[Unit, Error]
        Ok(())
      end
    LUMA
  }.freeze

  # 警告(LUMA-W001・W002)を出すが、型検査は通る入力(名前 => [ソース, 警告の code])。.lbc と stderr(警告)が C0 と一致する。
  WARNINGS = {
    "w001_binding_hides_a_local" => [<<~LUMA, "LUMA-W001"],
      enum T
        A(Int)
        B
      end
      def main: Int
        k = 10
        case A(3)
        in A(k)
          k
        in B
          0
        end + k
      end
    LUMA
    "w002_redundant_else" => [<<~LUMA, "LUMA-W002"]
      enum T
        A
        B
      end
      def main: Int
        case A
        in A
          1
        in B
          2
        else
          3
        end
      end
    LUMA
  }.freeze

  # `exec` した結果を C0 の .lbc と C1 の .lbc で比べる入力(VALID の名前)。
  EXEC = %w[
    st_basic_new_and_field st_nested_and_passed_around st_arguments_evaluated_left_to_right en_payload_and_binding
    en_recursive_list en_else_arm_and_wildcard en_arm_returns_early en_nested_case_and_struct_payload
    op_try_chain_and_early_err op_try_in_the_middle_of_an_expression op_nested_generics_table_order
    op_pop_get_with_cases
    trap_division_in_case_arm trap_array_index_in_struct_field trap_try_then_division
  ].freeze

  # EXEC のうち、実行が trap(終了コード1)で終わるもの。
  TRAPS = %w[trap_division_in_case_arm trap_array_index_in_struct_field trap_try_then_division].freeze

  VALID_TRAPS = {
    "trap_division_in_case_arm" => <<~LUMA,
      enum T
        A(Int)
        B
      end
      def main: Int
        case A(0)
        in A(d)
          10 / d
        in B
          0
        end
      end
    LUMA
    "trap_array_index_in_struct_field" => <<~LUMA,
      struct Bag
        xs: Array[Int]
      end
      def main: Int
        b = Bag.new(xs: [1, 2])
        b.xs[5]
      end
    LUMA
    "trap_try_then_division" => <<~LUMA
      def f(n: Int): Result[Int, String]
        Ok(n)
      end
      def g(n: Int): Result[Int, String]
        v = try(f(n))
        Ok(100 / v)
      end
      def main: Int
        case g(0)
        in Ok(v)
          v
        in Err(_)
          1
        end
      end
    LUMA
  }.freeze

  # 異なる Option[...] を n 個作る入力。深さ1の別々の型を、`def fN(a0: Array[T0], ...)`(13個ずつ)の本体の `a0.pop()` で作る(#76 と同じ方式)。
  # ユーザーの列挙型 2 個は単相化の上限(ジェネリックな具体的な型だけを数える。ADR 0016・0019、typecheck/generics.rb)に数えない。
  def self.limit_source(count, with_user_enums:)
    pairs = distinct_types.first(count).each_with_index.map { |t, i| ["a#{i}: Array[#{t}]", "  a#{i}.pop()\n"] }
    defs = pairs.each_slice(13).with_index.map do |group, i|
      "def f#{i}(#{group.map(&:first).join(', ')}): Int\n#{group.map(&:last).join}  0\nend\n"
    end
    enums = with_user_enums ? "enum E1\n  A1\nend\nenum E2\n  A2(E1)\nend\n" : ""
    "#{enums}#{defs.join}def main: Int\n  0\nend\n"
  end

  def self.distinct_types = DiffSh3CollectionInputs.distinct_types

  # 型検査で C0 が拒否する入力(名前 => [ソース, 診断の code])。診断(code・位置・文言)・終了コード2が C0 と一致し、.lbc は作られない。
  ERRORS = {
    # --- 宣言(T005・T002・T013) ---
    "t005_struct_name_is_reserved" => [<<~LUMA, "LUMA-T005"],
      struct Option
        x: Int
      end
      def main: Int
        0
      end
    LUMA
    "t005_struct_defined_twice" => [<<~LUMA, "LUMA-T005"],
      struct P
        x: Int
      end
      struct P
        y: Int
      end
      def main: Int
        0
      end
    LUMA
    "t005_struct_and_enum_share_a_name" => [<<~LUMA, "LUMA-T005"],
      struct P
        x: Int
      end
      enum P
        A
      end
      def main: Int
        0
      end
    LUMA
    "t005_enum_defined_twice" => [<<~LUMA, "LUMA-T005"],
      enum E
        A
      end
      enum E
        B
      end
      def main: Int
        0
      end
    LUMA
    "t005_enum_name_is_reserved" => [<<~LUMA, "LUMA-T005"],
      enum Result
        A
      end
      def main: Int
        0
      end
    LUMA
    "t005_constructor_defined_twice" => [<<~LUMA, "LUMA-T005"],
      enum E
        A
        B
      end
      enum F
        B
      end
      def main: Int
        0
      end
    LUMA
    "t005_constructor_named_like_prelude" => [<<~LUMA, "LUMA-T005"],
      enum E
        Some(Int)
      end
      def main: Int
        0
      end
    LUMA
    "t005_function_named_like_constructor" => [<<~LUMA, "LUMA-T005"],
      enum E
        A
      end
      def A: Int
        1
      end
      def main: Int
        0
      end
    LUMA
    "t005_parameter_named_like_constructor" => [<<~LUMA, "LUMA-T005"],
      enum E
        A
      end
      def f(A: Int): Int
        1
      end
      def main: Int
        0
      end
    LUMA
    "t005_variable_named_like_constructor" => [<<~LUMA, "LUMA-T005"],
      enum E
        A
      end
      def main: Int
        A = 1
        0
      end
    LUMA
    "t005_binding_named_like_constructor" => [<<~LUMA, "LUMA-T005"],
      enum E
        A(Int)
        B
      end
      def main: Int
        case A(1)
        in A(B)
          1
        in B
          2
        end
      end
    LUMA
    "t005_binding_bound_twice" => [<<~LUMA, "LUMA-T005"],
      enum E
        P(Int, Int)
      end
      def main: Int
        case P(1, 2)
        in P(a, a)
          a
        end
      end
    LUMA
    "t002_struct_field_type_undefined" => [<<~LUMA, "LUMA-T002"],
      struct P
        x: Missing
      end
      def main: Int
        0
      end
    LUMA
    "t002_enum_payload_type_undefined" => [<<~LUMA, "LUMA-T002"],
      enum E
        A(Missing)
      end
      def main: Int
        0
      end
    LUMA
    "t002_struct_new_of_undefined_struct" => [<<~LUMA, "LUMA-T002"],
      def main: Int
        Q.new(x: 1).x
      end
    LUMA
    "t013_field_declared_twice" => [<<~LUMA, "LUMA-T013"],
      struct P
        x: Int
        x: Bool
      end
      def main: Int
        0
      end
    LUMA
    "t013_field_named_new" => [<<~LUMA, "LUMA-T013"],
      struct P
        new: Int
      end
      def main: Int
        0
      end
    LUMA
    "t024_option_takes_one_argument" => [<<~LUMA, "LUMA-T024"],
      def f(x: Option[Int, Int]): Int
        0
      end
      def main: Int
        0
      end
    LUMA
    "t024_result_takes_two_arguments" => [<<~LUMA, "LUMA-T024"],
      def f(x: Result[Int]): Int
        0
      end
      def main: Int
        0
      end
    LUMA
    "t024_plain_enum_takes_no_arguments" => [<<~LUMA, "LUMA-T024"],
      enum E
        A
      end
      def f(x: E[Int]): Int
        0
      end
      def main: Int
        0
      end
    LUMA
    "t024_struct_takes_no_arguments" => [<<~LUMA, "LUMA-T024"],
      struct P
        x: Int
      end
      def f(x: P[Int]): Int
        0
      end
      def main: Int
        0
      end
    LUMA
    # --- 構造体の生成・フィールド(T014・T015・T001) ---
    "t014_unknown_field_in_new" => [<<~LUMA, "LUMA-T014"],
      struct P
        x: Int
      end
      def main: Int
        P.new(x: 1, z: 2).x
      end
    LUMA
    "t014_field_given_twice" => [<<~LUMA, "LUMA-T014"],
      struct P
        x: Int
        y: Int
      end
      def main: Int
        P.new(x: 1, x: 2, y: 3).x
      end
    LUMA
    "t014_missing_field" => [<<~LUMA, "LUMA-T014"],
      struct P
        x: Int
        y: Int
      end
      def main: Int
        P.new(x: 1).x
      end
    LUMA
    "t014_fields_out_of_declaration_order" => [<<~LUMA, "LUMA-T014"],
      struct P
        x: Int
        y: Int
      end
      def main: Int
        P.new(y: 2, x: 1).x
      end
    LUMA
    "t001_struct_field_value_type" => [<<~LUMA, "LUMA-T001"],
      struct P
        x: Int
      end
      def main: Int
        P.new(x: true).x
      end
    LUMA
    "t001_field_access_on_int" => [<<~LUMA, "LUMA-T001"],
      def main: Int
        x = 1
        x.foo
      end
    LUMA
    "t001_field_access_on_array" => [<<~LUMA, "LUMA-T001"],
      def main: Int
        xs = [1]
        xs.size
      end
    LUMA
    "t015_struct_has_no_such_field" => [<<~LUMA, "LUMA-T015"],
      struct P
        x: Int
      end
      def main: Int
        P.new(x: 1).y
      end
    LUMA
    "p003_field_write_is_not_supported" => [<<~LUMA, "LUMA-P003"],
      struct P
        x: Int
      end
      def main: Int
        p = P.new(x: 1)
        p.x = 2
        p.x
      end
    LUMA
    "t001_struct_equality" => [<<~LUMA, "LUMA-T001"],
      struct P
        x: Int
      end
      def main: Int
        a = P.new(x: 1)
        if a == a
          1
        else
          0
        end
      end
    LUMA
    "t001_enum_equality" => [<<~LUMA, "LUMA-T001"],
      enum E
        A
      end
      def main: Int
        if A == A
          1
        else
          0
        end
      end
    LUMA
    "t001_interpolate_struct" => [<<~'LUMA', "LUMA-T001"],
      struct P
        x: Int
      end
      def main: Int
        s = "v#{P.new(x: 1)}"
        0
      end
    LUMA
    "t004_assign_another_struct_type" => [<<~LUMA, "LUMA-T004"],
      struct P
        x: Int
      end
      struct Q
        x: Int
      end
      def main: Int
        a = P.new(x: 1)
        a = Q.new(x: 2)
        0
      end
    LUMA
    "t001_method_on_struct" => [<<~LUMA, "LUMA-T001"],
      struct P
        x: Int
      end
      def main: Int
        P.new(x: 1).len()
      end
    LUMA
    # --- コンストラクタ(T009・T001・T026) ---
    "t009_constructor_without_arguments" => [<<~LUMA, "LUMA-T009"],
      enum E
        A(Int)
      end
      def main: Int
        x = A
        0
      end
    LUMA
    "t009_constructor_too_few_arguments" => [<<~LUMA, "LUMA-T009"],
      enum E
        A(Int, Int)
      end
      def main: Int
        x = A(1)
        0
      end
    LUMA
    "t009_unit_constructor_called_with_arguments" => [<<~LUMA, "LUMA-T009"],
      enum E
        A
      end
      def main: Int
        x = A(1)
        0
      end
    LUMA
    "t001_constructor_argument_type" => [<<~LUMA, "LUMA-T001"],
      enum E
        A(Int)
      end
      def main: Int
        x = A(true)
        0
      end
    LUMA
    "t026_none_without_expected_type" => [<<~LUMA, "LUMA-T026"],
      def main: Int
        x = None
        0
      end
    LUMA
    "t026_ok_without_error_type" => [<<~LUMA, "LUMA-T026"],
      def main: Int
        x = Ok(1)
        0
      end
    LUMA
    "t001_some_does_not_match_annotation" => [<<~LUMA, "LUMA-T001"],
      def main: Int
        x: Option[Int] = Some(true)
        0
      end
    LUMA
    "t007_option_returned_where_int_is_expected" => [<<~LUMA, "LUMA-T007"],
      def f: Int
        return Some(1)
      end
      def main: Int
        0
      end
    LUMA
    # --- case/in(T018・T016・T017・T008・T003) ---
    "t018_case_subject_is_not_an_enum" => [<<~LUMA, "LUMA-T018"],
      def main: Int
        case 1
        in A
          0
        end
      end
    LUMA
    "t018_unknown_constructor_in_pattern" => [<<~LUMA, "LUMA-T018"],
      enum E
        A
      end
      def main: Int
        case A
        in Zed
          0
        end
      end
    LUMA
    "t018_constructor_of_another_enum" => [<<~LUMA, "LUMA-T018"],
      enum E
        A
      end
      enum F
        B
      end
      def main: Int
        case A
        in B
          0
        end
      end
    LUMA
    "t018_pattern_arity" => [<<~LUMA, "LUMA-T018"],
      enum E
        A(Int, Int)
      end
      def main: Int
        case A(1, 2)
        in A(x)
          x
        end
      end
    LUMA
    "t016_case_is_not_exhaustive" => [<<~LUMA, "LUMA-T016"],
      enum E
        A
        B
        C
      end
      def main: Int
        case A
        in A
          1
        end
      end
    LUMA
    "t016_option_without_none" => [<<~LUMA, "LUMA-T016"],
      def main: Int
        x: Option[Int] = Some(1)
        case x
        in Some(v)
          v
        end
      end
    LUMA
    "t017_unreachable_arm_for_same_constructor" => [<<~LUMA, "LUMA-T017"],
      enum E
        A
        B
      end
      def main: Int
        case A
        in A
          1
        in A
          2
        in B
          3
        end
      end
    LUMA
    "t008_case_arms_have_different_types" => [<<~LUMA, "LUMA-T008"],
      enum E
        A
        B
      end
      def main: Int
        x = case A
        in A
          1
        in B
          true
        end
        0
      end
    LUMA
    "t008_case_statement_with_non_unit_arms" => [<<~LUMA, "LUMA-T008"],
      enum E
        A
        B
      end
      def main: Int
        case A
        in A
          1
        in B
          2
        end
        0
      end
    LUMA
    "t003_assigned_in_only_one_arm" => [<<~LUMA, "LUMA-T003"],
      enum E
        A
        B
      end
      def main: Int
        case A
        in A
          x = 1
        in B
          ()
        end
        x
      end
    LUMA
    "t002_binding_not_visible_after_the_arm" => [<<~LUMA, "LUMA-T002"],
      enum E
        A(Int)
      end
      def main: Int
        case A(1)
        in A(v)
          v
        end
        v
      end
    LUMA
    "t046_qualified_call_in_case_arm" => [<<~LUMA, "LUMA-T046"],
      enum E
        A
      end
      def main: Int
        case A
        in A
          Foo::bar(1)
        end
      end
    LUMA
    "t046_qualified_call_in_struct_field" => [<<~LUMA, "LUMA-T046"],
      struct P
        x: Int
      end
      def main: Int
        P.new(x: Foo::bar(1)).x
      end
    LUMA
    "t046_qualified_call_in_try_operand" => [<<~LUMA, "LUMA-T046"],
      def f: Result[Int, String]
        Ok(try(Foo::bar(1)))
      end
      def main: Int
        0
      end
    LUMA
    # --- try(T019・T001・T021) ---
    "t019_try_in_function_not_returning_result" => [<<~LUMA, "LUMA-T019"],
      def f: Result[Int, String]
        Ok(1)
      end
      def main: Int
        try(f())
      end
    LUMA
    "t001_try_needs_a_result_value" => [<<~LUMA, "LUMA-T001"],
      def f: Result[Int, String]
        x = try(1)
        Ok(x)
      end
      def main: Int
        0
      end
    LUMA
    "t021_try_error_type_mismatch" => [<<~LUMA, "LUMA-T021"],
      def g: Result[Int, Int]
        Ok(1)
      end
      def f: Result[Int, String]
        x = try(g())
        Ok(x)
      end
      def main: Int
        0
      end
    LUMA
    "t001_try_on_option" => [<<~LUMA, "LUMA-T001"],
      def f: Result[Int, String]
        x = try(Some(1))
        Ok(x)
      end
      def main: Int
        0
      end
    LUMA
    # --- main(T012)・単相化の上限(T022) ---
    "t003_assigned_only_in_the_last_arm" => [<<~LUMA, "LUMA-T003"],
      enum E
        A
        B
      end
      def main: Int
        case A
        in A
          ()
        in B
          x = 1
        end
        x
      end
    LUMA
    "t046_qualified_call_in_case_subject" => [<<~LUMA, "LUMA-T046"],
      enum E
        A
      end
      def main: Int
        case Foo::bar(1)
        in A
          0
        end
      end
    LUMA
    "t026_none_statement_is_not_the_last_expression" => [<<~LUMA, "LUMA-T026"],
      def f: Option[Int]
        None
        Some(1)
      end
      def main: Int
        0
      end
    LUMA
    "t012_main_returns_option" => [<<~LUMA, "LUMA-T012"],
      def main: Option[Int]
        Some(1)
      end
    LUMA
    "t012_only_definitions_without_main" => [<<~LUMA, "LUMA-T012"],
      struct P
        x: Int
      end
      enum E
        A
      end
    LUMA
    "t002_main_result_with_undefined_error_type" => [<<~LUMA, "LUMA-T002"],
      def main: Result[Unit, Error]
        Ok(())
      end
    LUMA
    "t022_option_instance_limit_with_user_enums" => [limit_source(129, with_user_enums: true), "LUMA-T022"],
    # --- 順序(最初の診断だけを出す) ---
    "order_declaration_error_before_function_error" => [<<~LUMA, "LUMA-T002"],
      def main: Int
        1 + true
      end
      struct P
        x: Missing
      end
    LUMA
    "order_enum_payloads_before_struct_fields" => [<<~LUMA, "LUMA-T002"],
      struct P
        x: MissingStruct
      end
      enum E
        A(MissingEnum)
      end
      def main: Int
        0
      end
    LUMA
    "order_signature_before_body" => [<<~LUMA, "LUMA-T002"],
      def f: Int
        1 + true
      end
      def g(x: Missing): Int
        0
      end
      def main: Int
        0
      end
    LUMA
    "order_first_body_error_wins_over_later_case_error" => [<<~LUMA, "LUMA-T001"]
      enum E
        A
      end
      def f: Int
        1 + true
      end
      def g: Int
        case 1
        in A
          0
        end
      end
      def main: Int
        0
      end
    LUMA
  }.freeze

  # 範囲外の入力(名前 => [ソース, 「未対応」の表示に含まれる構文の名前])。C1 は未対応と明示して非0で終わる(成功を装わない)。
  UNSUPPORTED = {
    "generic_enum_definition" => [<<~LUMA, "ジェネリックな enum"],
      enum Box[T]
        Full(T)
        Empty
      end
      def main: Int
        0
      end
    LUMA
    "unsupported_inside_case_arm" => [<<~LUMA, "defer"],
      enum E
        A
      end
      def main: Int
        case A
        in A
          defer do
            ()
          end
          1
        end
      end
    LUMA
    "unsupported_in_struct_field_value" => [<<~LUMA, "do ブロック"],
      struct P
        x: Int
      end
      def f(n: Int): Int
        n
      end
      def main: Int
        P.new(x: f(1) do
          ()
        end).x
      end
    LUMA
    "unsupported_in_try_operand" => [<<~LUMA, "組込み関数 host_args"],
      def f: Result[Int, String]
        Ok(try(Ok(host_args().len())))
      end
      def main: Int
        0
      end
    LUMA
    "unsupported_require_after_struct" => [<<~LUMA, "require"],
      struct P
        x: Int
      end
      require "std/io"
      def main: Int
        0
      end
    LUMA
    "first_unsupported_wins_over_a_later_struct_error" => [<<~LUMA, "module"]
      module M
        def f: Int
          1
        end
      end
      struct P
        x: Missing
      end
      def main: Int
        0
      end
    LUMA
  }.freeze

  # 範囲内の例(examples/ のうち、この単位の範囲で書かれたもの)と、列挙型・構造体だけの stdlib/error.lm(main が無いので、C0 は T012 を出す。
  # C1 が同じ診断を出すことを比べる)。
  IN_SCOPE_FILES = %w[examples/structs.lm examples/enums.lm examples/result.lm examples/mir_struct.lm
                      examples/mir_enum.lm examples/mir_try.lm stdlib/error.lm].freeze

  # `build` の VALID のうち、時間を抑えるために別扱いにする境界の入力(128 個ちょうどなら通る)。
  LIMIT_VALID = { "t022_boundary_128_instances_with_user_enums" => limit_source(128, with_user_enums: true) }.freeze
end
