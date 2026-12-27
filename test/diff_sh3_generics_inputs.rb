# frozen_string_literal: true

# Issue #79(SH3: ジェネリック関数の単相化と interface/impl のコンパイル。境界 `[T: Iface]` を含まない)の差分テストで使う入力。C0 の `build`
# (.lbc のバイト列・診断・終了コード)を基準に C1 と比べる。根拠: docs/spec/self_hosting.md 3節・4節・7節 SH3・8節、ADR 0006 第3節・0016 第3節・
# 0022(型適用と単相化)・0026(interface/impl)・0079(構造体は不変)・0088・0093〜0096・0100・0103(この単位)、
# lib/luma/typecheck/{generic_functions,specialization,instantiation,interfaces,impls}.rb(型検査の規則)、
# lib/luma/interfaces.rb(下げた関数の名前 `Type@Iface.method`)。
# 診断の code の期待値(ERRORS の第2要素)は、C0 の出力をなぞるだけにしないため、C0 の規則(上のファイル)から手で固定している。
# Lumaのソースは `<<~LUMA`(補間のないもの)で、書いたとおりに置く。
module DiffSh3GenericsInputs # rubocop:disable Metrics/ModuleLength -- 行数の大半は、検査対象のLumaソースの表(データ)
  # 単相化の総数の上限(256。specialization.rb の MAX_FUNCTION_INSTANCES)を試す入力。型引数は、互いに異なる型の名前の列(短い順)。値の引数は
  # 要らない(`f[T](0)` は型パラメータを引数に使わない)。呼出しの後に型エラー(`true + 1`)を置くので、上限を超えなければ T001、超えれば
  # その手前で T022 になる(特殊化の本体の検査・コード生成の前に止まるので、C1 の実行が短くて済む)。
  def self.distinct_types(count)
    base = %w[Int Bool Unit String Bytes]
    arrays = base.flat_map { |b| [b, "Array[#{b}]", "Array[Array[#{b}]]", "Array[Array[Array[#{b}]]]"] }
    maps = %w[Int String Bool].product(arrays).map { |k, v| "Map[#{k},#{v}]" }
    nested = %w[Int String Bool].product(maps).map { |k, m| "Map[#{k},#{m}]" }
    wrapped = (maps + nested).flat_map { |m| [m, "Array[#{m}]", "Array[Array[#{m}]]"] }
    (arrays + wrapped).uniq.sort_by { |t| [t.length, t] }.first(count)
  end

  def self.instances_source(count)
    calls = distinct_types(count).map { |t| "f[#{t}](0)\n" }.join
    "def f[T](n: Int): Int\n  n\nend\ndef main: Int\n#{calls}true + 1\n0\nend\n"
  end

  # 範囲内で C0 が受理し、警告も出さない入力(名前 => ソース)。.lbc がバイト一致し、stderr は空。
  VALID = {
    # --- ジェネリック関数(ADR 0006・0022) ---
    "g_id_basic" => <<~LUMA,
      def id[T](x: T): T
        x
      end
      def main: Int
        id[Int](40) + bytesize(id[String]("hi"))
      end
    LUMA
    "g_two_type_params" => <<~LUMA,
      def second[A, B](a: A, b: B): B
        b
      end
      def first[A, B](a: A, b: B): A
        a
      end
      def main: Int
        if second[Int, Bool](1, true)
          first[Int, String](5, "x") + second[String, Int]("a", 2)
        else
          0
        end
      end
    LUMA
    "g_instance_table_order_follows_first_use" => <<~LUMA,
      def twice[T](x: T): Array[T]
        [x, x]
      end
      def main: Int
        a = twice[Int](1)
        b = twice[Bool](true)
        c = twice[Int](2)
        a.len() + b.len() + c.len()
      end
      def helper: Int
        1
      end
    LUMA
    "g_generic_calls_generic_instances_follow_check_order" => <<~LUMA,
      def f[T](x: T): T
        x
      end
      def g[T](x: T): T
        f[T](x)
      end
      def h[T](x: T): Array[T]
        [g[T](x)]
      end
      def main: Int
        a = h[Int](1)
        b = g[Bool](true)
        c = f[String]("s")
        a.len() + bytesize(c)
      end
    LUMA
    "g_nested_and_collection_type_args" => <<~LUMA,
      def id[T](x: T): T
        x
      end
      def main: Int
        xs = id[Array[Int]]([1, 2, 3])
        m = id[Map[String, Int]](Map[String, Int]())
        o = id[Option[Int]](Some(4))
        n = case o
             in Some(v)
               v
             in None
               0
             end
        xs.len() + m.len() + n
      end
    LUMA
    "g_option_and_default_value" => <<~LUMA,
      def unwrap_or[T](o: Option[T], fallback: T): T
        case o
        in Some(v)
          v
        in None
          fallback
        end
      end
      def main: Int
        unwrap_or[Int](None, 7) + unwrap_or[Int](Some(1), 0)
      end
    LUMA
    "g_self_recursion_with_the_same_parameters" => <<~LUMA,
      def count[T](x: T, n: Int): Int
        if n == 0
          0
        else
          1 + count[T](x, n - 1)
        end
      end
      def main: Int
        count[Int](5, 4) + count[String]("a", 2)
      end
    LUMA
    "g_struct_and_enum_as_type_args" => <<~LUMA,
      struct P
        x: Int
      end
      enum Color
        Red
        Blue(Int)
      end
      def id[T](v: T): T
        v
      end
      def main: Int
        c = case id[Color](Blue(3))
            in Red
              0
            in Blue(n)
              n
            end
        id[P](P.new(x: 4)).x + c
      end
    LUMA
    "g_unused_generic_adds_no_function" => <<~LUMA,
      def never[T](x: T, y: Array[T]): Option[T]
        if y.len() == 0
          Some(x)
        else
          None
        end
      end
      def main: Int
        1
      end
    LUMA
    "g_same_instance_is_shared" => <<~LUMA,
      def id[T](x: T): T
        x
      end
      def main: Int
        id[Int](1) + id[Int](2) + id[Int](3)
      end
    LUMA
    "g_local_annotation_with_type_parameter" => <<~LUMA,
      def pair[T](x: T): Array[T]
        y: T = x
        z: Array[T] = [y]
        z
      end
      def main: Int
        pair[Int](1).len() + pair[String]("a").len()
      end
    LUMA
    "g_result_with_type_parameter_and_try" => <<~LUMA,
      def ok_or[T](o: Option[T], e: String): Result[T, String]
        case o
        in Some(v)
          Ok(v)
        in None
          Err(e)
        end
      end
      def get[T](o: Option[T]): Result[T, String]
        v = try(ok_or[T](o, "none"))
        Ok(v)
      end
      def run: Result[Int, String]
        a = try(get[Int](Some(3)))
        Ok(a)
      end
      def main: Int
        case run()
        in Ok(n)
          n
        in Err(_)
          -1
        end
      end
    LUMA
    "g_array_methods_in_generic_body" => <<~LUMA,
      def first[T](xs: Array[T]): Option[T]
        if xs.len() == 0
          None
        else
          Some(xs[0])
        end
      end
      def push_twice[T](xs: Array[T], x: T): Int
        xs.push(x)
        xs.push(x)
        xs.len()
      end
      def main: Int
        a = [1, 2]
        n = push_twice[Int](a, 9)
        case first[Int](a)
        in Some(v)
          v + n
        in None
          0
        end
      end
    LUMA
    "g_generic_in_arguments_left_to_right" => <<~LUMA,
      def id[T](x: T): T
        x
      end
      def add(a: Int, b: Int): Int
        a - b
      end
      def main: Int
        add(id[Int](10), id[Int](3))
      end
    LUMA
    "g_instance_from_a_plain_function_and_main" => <<~LUMA,
      def id[T](x: T): T
        x
      end
      def a: Int
        id[Bool](true)
        id[Int](1)
      end
      def main: Int
        id[String]("s")
        a() + id[Int](2)
      end
    LUMA
    "g_string_and_bytes_in_generic_body" => <<~'LUMA',
      def show[T](x: T, label: String): String
        "#{label}!"
      end
      def size[T](b: Bytes, x: T): Int
        byte_length(b)
      end
      def main: Int
        bytesize(show[Int](1, "a")) + size[Bool](to_bytes("xyz"), true)
      end
    LUMA
    "g_while_and_assignment_in_generic_body" => <<~LUMA,
      def repeat[T](x: T, n: Int): Int
        i = 0
        total = 0
        while i < n
          total = total + 2
          i = i + 1
        end
        total
      end
      def main: Int
        repeat[Int](1, 3) + repeat[Bool](true, 2)
      end
    LUMA
    # --- interface と impl(ADR 0026) ---
    "i_struct_method_basic" => <<~LUMA,
      interface Shape
        def area: Int
      end
      struct Rect
        w: Int
        h: Int
      end
      impl Shape for Rect
        def area: Int
          self.w * self.h
        end
      end
      def main: Int
        Rect.new(w: 3, h: 4).area()
      end
    LUMA
    "i_impl_methods_follow_plain_functions_in_the_table" => <<~LUMA,
      interface Shape
        def area: Int
      end
      struct Rect
        w: Int
      end
      impl Shape for Rect
        def area: Int
          self.w
        end
      end
      def helper(r: Rect): Int
        r.area()
      end
      def main: Int
        helper(Rect.new(w: 2))
      end
    LUMA
    "i_two_interfaces_on_one_type_and_two_types_on_one" => <<~LUMA,
      interface Reader
        def read(n: Int): Int
      end
      interface Writer
        def write(n: Int): Int
      end
      struct Pipe
        id: Int
      end
      struct Other
        k: Int
      end
      impl Reader for Pipe
        def read(n: Int): Int
          n + self.id
        end
      end
      impl Writer for Pipe
        def write(n: Int): Int
          n * self.id
        end
      end
      impl Reader for Other
        def read(n: Int): Int
          n - self.k
        end
      end
      def main: Int
        p = Pipe.new(id: 2)
        o = Other.new(k: 1)
        p.read(1) + p.write(5) + o.read(10)
      end
    LUMA
    "i_enum_receiver_with_case_on_self" => <<~LUMA,
      interface Weight
        def weight: Int
      end
      enum Tag
        Small
        Big(Int)
      end
      impl Weight for Tag
        def weight: Int
          case self
          in Small
            1
          in Big(n)
            n
          end
        end
      end
      def main: Int
        Big(30).weight() + Small.weight()
      end
    LUMA
    "i_method_calls_method_and_takes_arguments" => <<~LUMA,
      interface Shape
        def area: Int
        def scale(k: Int): Int
      end
      struct Rect
        w: Int
        h: Int
      end
      impl Shape for Rect
        def scale(k: Int): Int
          self.area() * k
        end
        def area: Int
          self.w * self.h
        end
      end
      def main: Int
        r = Rect.new(w: 3, h: 4)
        r.area() + r.scale(2)
      end
    LUMA
    "i_method_result_option_and_enum_table_order" => <<~LUMA,
      interface Finder
        def find(k: Int): Option[Int]
        def check(k: Int): Result[Bool, String]
      end
      struct Table
        n: Int
      end
      impl Finder for Table
        def find(k: Int): Option[Int]
          if k < self.n
            Some(k)
          else
            None
          end
        end
        def check(k: Int): Result[Bool, String]
          if k < 0
            Err("neg")
          else
            Ok(true)
          end
        end
      end
      def main: Int
        t = Table.new(n: 3)
        a = case t.find(2)
            in Some(v)
              v
            in None
              0
            end
        b = case t.check(1)
            in Ok(_)
              10
            in Err(_)
              20
            end
        a + b
      end
    LUMA
    "i_method_chain_and_field_receiver" => <<~LUMA,
      interface Step
        def next_node: Node
        def val: Int
      end
      struct Node
        v: Int
      end
      struct Holder
        n: Node
      end
      impl Step for Node
        def next_node: Node
          Node.new(v: self.v + 1)
        end
        def val: Int
          self.v
        end
      end
      def main: Int
        h = Holder.new(n: Node.new(v: 1))
        h.n.next_node().next_node().val()
      end
    LUMA
    "i_interface_declared_without_impl_and_forward_struct" => <<~LUMA,
      interface Unused
        def make(x: Later): Later
      end
      struct Later
        x: Int
      end
      def main: Int
        Later.new(x: 1).x
      end
    LUMA
    "i_impl_before_struct_and_arguments_left_to_right" => <<~LUMA,
      interface Calc
        def sub(a: Int, b: Int): Int
      end
      impl Calc for Acc
        def sub(a: Int, b: Int): Int
          self.base + a - b
        end
      end
      struct Acc
        base: Int
      end
      def main: Int
        Acc.new(base: 100).sub(30, 5)
      end
    LUMA
    "i_generic_instance_created_inside_a_method" => <<~LUMA,
      interface Get
        def get: Int
      end
      struct Box
        v: Int
      end
      impl Get for Box
        def get: Int
          id[Int](self.v)
        end
      end
      def id[T](x: T): T
        x
      end
      def main: Int
        b = Box.new(v: 5)
        id[Int](1) + b.get() + id[Box](b).get()
      end
    LUMA
    "i_method_with_array_and_string_parameters" => <<~'LUMA',
      interface Text
        def join(xs: Array[String], sep: String): String
      end
      struct J
        k: Int
      end
      impl Text for J
        def join(xs: Array[String], sep: String): String
          "#{xs[0]}#{sep}#{xs[1]}"
        end
      end
      def main: Int
        bytesize(J.new(k: 0).join(["ab", "cd"], "-"))
      end
    LUMA
    "i_trap_division_in_a_method" => <<~LUMA,
      interface Div
        def div(d: Int): Int
      end
      struct N
        v: Int
      end
      impl Div for N
        def div(d: Int): Int
          self.v / d
        end
      end
      def main: Int
        N.new(v: 10).div(0)
      end
    LUMA
    "gi_generic_function_takes_a_struct_with_impl" => <<~LUMA,
      interface Get
        def get: Int
      end
      struct Box
        v: Int
      end
      impl Get for Box
        def get: Int
          self.v
        end
      end
      def wrap[T](x: T): Array[T]
        [x]
      end
      def main: Int
        xs = wrap[Box](Box.new(v: 7))
        xs[0].get()
      end
    LUMA
    "g_parameter_slots_follow_declaration_order" => <<~LUMA,
      def sub[T](x: T, a: Int, b: Int): Int
        b - a
      end
      def main: Int
        sub[Bool](true, 1, 5)
      end
    LUMA
    "g_trap_division_in_a_generic_function" => <<~LUMA,
      def div[T](x: T, d: Int): Int
        10 / d
      end
      def main: Int
        div[Int](1, 0)
      end
    LUMA
    # --- #80 との統合: impl のメソッドの中の defer(以前は未対応) ---
    "defer_inside_an_impl_method" => <<~LUMA
      interface I
        def f: Int
      end
      struct P
        x: Int
      end
      impl I for P
        def f: Int
          defer do
            ()
          end
          1
        end
      end
      def main: Int
        0
      end
    LUMA
  }.freeze

  # 同じソースの警告が、型パラメータを不透明な型にした検査と各特殊化で重複しても、1つだけ出る(C0 の warnings.uniq!)。
  WARNINGS = {
    "w001_dedupe_across_validation_and_instances" => [<<~LUMA, "LUMA-W001", 1],
      def pick[T](o: Option[T], d: T): T
        n = 0
        case o
        in Some(n)
          n
        in None
          d
        end
      end
      def main: Int
        a = pick[Int](Some(1), 2)
        b = pick[Bool](None, true)
        a
      end
    LUMA
    "w001_distinct_warnings_in_one_generic_are_both_kept" => [<<~LUMA, "LUMA-W001", 2]
      def two[T](o: Option[T], p: Option[T], d: T): T
        n = 0
        m = 0
        a = case o
            in Some(n)
              n
            in None
              d
            end
        case p
        in Some(m)
          m
        in None
          d
        end
      end
      def main: Int
        two[Int](Some(1), None, 3)
      end
    LUMA
  }.freeze

  # `exec` した結果を C0 の .lbc と C1 の .lbc で比べる入力(VALID の名前)。
  EXEC = %w[
    g_id_basic g_two_type_params g_generic_calls_generic_instances_follow_check_order g_nested_and_collection_type_args
    g_result_with_type_parameter_and_try g_array_methods_in_generic_body g_struct_and_enum_as_type_args
    i_struct_method_basic i_two_interfaces_on_one_type_and_two_types_on_one i_enum_receiver_with_case_on_self
    i_method_chain_and_field_receiver i_generic_instance_created_inside_a_method
    gi_generic_function_takes_a_struct_with_impl
    g_trap_division_in_a_generic_function i_trap_division_in_a_method
  ].freeze
  TRAPS = %w[g_trap_division_in_a_generic_function i_trap_division_in_a_method].freeze

  # 範囲内で C0 が診断を出す入力(名前 => [ソース, code])。stderr・終了コード2・.lbc なし。診断は最初の1件だけ。
  ERRORS = {
    # --- 型適用・型引数(T024・T002・T001・T009) ---
    "t024_no_type_arguments_given" => [<<~LUMA, "LUMA-T024"],
      def id[T](x: T): T
        x
      end
      def main: Int
        id(1)
      end
    LUMA
    "t024_too_many_type_arguments" => [<<~LUMA, "LUMA-T024"],
      def id[T](x: T): T
        x
      end
      def main: Int
        id[Int, Int](1)
      end
    LUMA
    "t024_non_generic_function_with_type_arguments" => [<<~LUMA, "LUMA-T024"],
      def f(x: Int): Int
        x
      end
      def main: Int
        f[Int](1)
      end
    LUMA
    "t024_type_parameter_takes_no_type_arguments" => [<<~LUMA, "LUMA-T024"],
      def f[T](x: T[Int]): Int
        1
      end
      def main: Int
        f[Int](1)
      end
    LUMA
    "t002_undefined_type_argument" => [<<~LUMA, "LUMA-T002"],
      def id[T](x: T): T
        x
      end
      def main: Int
        id[Missing](1)
      end
    LUMA
    "t002_undefined_generic_function" => [<<~LUMA, "LUMA-T002"],
      def main: Int
        nosuch[Int](1)
      end
    LUMA
    "t001_argument_does_not_match_the_type_argument" => [<<~LUMA, "LUMA-T001"],
      def id[T](x: T): T
        x
      end
      def main: Int
        id[Int](true)
      end
    LUMA
    "t009_wrong_number_of_arguments_names_the_instance" => [<<~LUMA, "LUMA-T009"],
      def id[T](x: T): T
        x
      end
      def main: Int
        id[Int](1, 2)
      end
    LUMA
    "t001_result_of_the_instance_is_the_type_argument" => [<<~LUMA, "LUMA-T001"],
      def id[T](x: T): T
        x
      end
      def main: Int
        id[Bool](true) + 1
      end
    LUMA
    # --- ジェネリック関数の宣言(T005・T023・T002・T045) ---
    "t005_generic_and_plain_function_share_a_name" => [<<~LUMA, "LUMA-T005"],
      def f(x: Int): Int
        x
      end
      def f[T](x: T): T
        x
      end
      def main: Int
        0
      end
    LUMA
    "t005_plain_function_after_generic_of_the_same_name" => [<<~LUMA, "LUMA-T005"],
      def f[T](x: T): T
        x
      end
      def f(x: Int): Int
        x
      end
      def main: Int
        0
      end
    LUMA
    "t005_two_generic_functions_share_a_name" => [<<~LUMA, "LUMA-T005"],
      def f[T](x: T): T
        x
      end
      def f[U](x: U): U
        x
      end
      def main: Int
        0
      end
    LUMA
    "t005_generic_function_named_like_a_builtin" => [<<~LUMA, "LUMA-T005"],
      def bytesize[T](x: T): Int
        1
      end
      def main: Int
        0
      end
    LUMA
    "t005_generic_function_named_Map" => [<<~LUMA, "LUMA-T005"],
      def Map[T](x: T): Int
        1
      end
      def main: Int
        0
      end
    LUMA
    "t005_duplicate_type_parameter" => [<<~LUMA, "LUMA-T005"],
      def f[T, T](x: T): Int
        1
      end
      def main: Int
        0
      end
    LUMA
    "t005_type_parameter_named_like_a_struct" => [<<~LUMA, "LUMA-T005"],
      struct P
        x: Int
      end
      def f[P](x: P): Int
        1
      end
      def main: Int
        0
      end
    LUMA
    "t005_type_parameter_named_like_an_enum" => [<<~LUMA, "LUMA-T005"],
      enum E
        A
      end
      def f[E](x: Int): Int
        1
      end
      def main: Int
        0
      end
    LUMA
    "t005_type_parameter_named_like_a_builtin_type" => [<<~LUMA, "LUMA-T005"],
      def f[Int](x: Int): Int
        1
      end
      def main: Int
        0
      end
    LUMA
    "t005_generic_function_named_like_a_constructor" => [<<~LUMA, "LUMA-T005"],
      enum E
        A
      end
      def A[T](x: T): Int
        1
      end
      def main: Int
        0
      end
    LUMA
    "t023_more_than_four_type_parameters" => [<<~LUMA, "LUMA-T023"],
      def f[A, B, C, D, E](x: A): Int
        1
      end
      def main: Int
        0
      end
    LUMA
    "t002_undefined_type_in_a_generic_signature" => [<<~LUMA, "LUMA-T002"],
      def f[T](x: Missing): T
        x
      end
      def main: Int
        0
      end
    LUMA
    "t002_undefined_return_type_in_a_generic_signature" => [<<~LUMA, "LUMA-T002"],
      def f[T](x: T): Missing
        x
      end
      def main: Int
        0
      end
    LUMA
    "t045_type_application_without_a_call" => [<<~LUMA, "LUMA-T045"],
      def id[T](x: T): T
        x
      end
      def main: Int
        id[Int]
      end
    LUMA
    # --- 本体は、型パラメータを不透明な型として、使われなくても1度検査する(T001・T007) ---
    "t001_arithmetic_on_a_type_parameter_even_if_unused" => [<<~LUMA, "LUMA-T001"],
      def add[T](x: T, y: T): T
        x + y
      end
      def main: Int
        0
      end
    LUMA
    "t001_equality_on_a_type_parameter" => [<<~LUMA, "LUMA-T001"],
      def same[T](x: T, y: T): Bool
        x == y
      end
      def main: Int
        0
      end
    LUMA
    "t001_interpolating_a_type_parameter" => [<<~'LUMA', "LUMA-T001"],
      def show[T](x: T): String
        "v=#{x}"
      end
      def main: Int
        0
      end
    LUMA
    "t001_method_on_an_unbounded_type_parameter" => [<<~LUMA, "LUMA-T001"],
      def f[T](x: T): Int
        x.size()
      end
      def main: Int
        0
      end
    LUMA
    "t007_type_parameter_returned_where_int_is_declared" => [<<~LUMA, "LUMA-T007"],
      def f[T](x: T): Int
        x
      end
      def main: Int
        0
      end
    LUMA
    "t001_generic_body_error_precedes_a_plain_body_error" => [<<~LUMA, "LUMA-T001"],
      def main: Int
        true + 1
      end
      def f[T](x: T): T
        x + x
      end
    LUMA
    "t001_error_inside_an_instance_of_a_used_generic" => [<<~LUMA, "LUMA-T001"],
      def f[T](x: T): Int
        1 + true
      end
      def main: Int
        f[Int](1)
      end
    LUMA
    # --- 単相化の上限と多相再帰(T022) ---
    "t022_polymorphic_self_call" => [<<~LUMA, "LUMA-T022"],
      def f[T](x: T): Int
        f[Array[T]]([x])
      end
      def main: Int
        f[Int](1)
      end
    LUMA
    "t022_mutual_recursion_exceeds_the_depth_limit" => [<<~LUMA, "LUMA-T022"],
      def f[T](x: T): Int
        g[Array[T]]([x])
      end
      def g[T](x: T): Int
        f[Array[T]]([x])
      end
      def main: Int
        f[Int](1)
      end
    LUMA
    "t022_more_than_256_instances" => [instances_source(257), "LUMA-T022"],
    "t001_after_exactly_256_instances_the_limit_is_not_reached" => [instances_source(256), "LUMA-T001"],
    # --- interface と impl の宣言(T060・T061・T062・T063・T064・T065・T067・T068・T005・T002) ---
    "t060_impl_of_an_undefined_interface" => [<<~LUMA, "LUMA-T060"],
      struct P
        x: Int
      end
      impl Nope for P
        def f: Int
          1
        end
      end
      def main: Int
        0
      end
    LUMA
    "t002_impl_for_an_undefined_type" => [<<~LUMA, "LUMA-T002"],
      interface I
        def f: Int
      end
      impl I for Missing
        def f: Int
          1
        end
      end
      def main: Int
        0
      end
    LUMA
    "t061_impl_for_a_builtin_type" => [<<~LUMA, "LUMA-T061"],
      interface I
        def f: Int
      end
      impl I for Int
        def f: Int
          1
        end
      end
      def main: Int
        0
      end
    LUMA
    "t061_impl_for_a_prelude_generic_enum" => [<<~LUMA, "LUMA-T061"],
      interface I
        def f: Int
      end
      impl I for Option[Int]
        def f: Int
          1
        end
      end
      def main: Int
        0
      end
    LUMA
    "t067_impl_for_an_interface" => [<<~LUMA, "LUMA-T067"],
      interface I
        def f: Int
      end
      impl I for I
        def f: Int
          1
        end
      end
      def main: Int
        0
      end
    LUMA
    "t062_type_implements_the_interface_twice" => [<<~LUMA, "LUMA-T062"],
      interface I
        def f: Int
      end
      struct P
        x: Int
      end
      impl I for P
        def f: Int
          1
        end
      end
      impl I for P
        def f: Int
          2
        end
      end
      def main: Int
        0
      end
    LUMA
    "t063_method_is_not_declared_by_the_interface" => [<<~LUMA, "LUMA-T063"],
      interface I
        def f: Int
      end
      struct P
        x: Int
      end
      impl I for P
        def f: Int
          1
        end
        def g: Int
          2
        end
      end
      def main: Int
        0
      end
    LUMA
    "t064_impl_lacks_a_method" => [<<~LUMA, "LUMA-T064"],
      interface I
        def f: Int
        def g: Int
        def h: Int
      end
      struct P
        x: Int
      end
      impl I for P
        def g: Int
          2
        end
      end
      def main: Int
        0
      end
    LUMA
    "t065_parameter_type_differs" => [<<~LUMA, "LUMA-T065"],
      interface I
        def f(x: Int): Int
      end
      struct P
        x: Int
      end
      impl I for P
        def f(x: Bool): Int
          1
        end
      end
      def main: Int
        0
      end
    LUMA
    "t065_return_type_differs" => [<<~LUMA, "LUMA-T065"],
      interface I
        def f: Int
      end
      struct P
        x: Int
      end
      impl I for P
        def f: Bool
          true
        end
      end
      def main: Int
        0
      end
    LUMA
    "t065_parameter_count_differs" => [<<~LUMA, "LUMA-T065"],
      interface I
        def f(x: Int): Int
      end
      struct P
        x: Int
      end
      impl I for P
        def f(x: Int, y: Int): Int
          1
        end
      end
      def main: Int
        0
      end
    LUMA
    "t068_method_with_type_parameters" => [<<~LUMA, "LUMA-T068"],
      interface I
        def f(x: Int): Int
      end
      struct P
        x: Int
      end
      impl I for P
        def f[T](x: Int): Int
          1
        end
      end
      def main: Int
        0
      end
    LUMA
    "t005_impl_method_declares_self" => [<<~LUMA, "LUMA-T005"],
      interface I
        def f(x: Int): Int
      end
      struct P
        x: Int
      end
      impl I for P
        def f(self: Int, x: Int): Int
          1
        end
      end
      def main: Int
        0
      end
    LUMA
    "t005_impl_method_repeats_a_parameter_name" => [<<~LUMA, "LUMA-T005"],
      interface I
        def f(x: Int, y: Int): Int
      end
      struct P
        x: Int
      end
      impl I for P
        def f(x: Int, x: Int): Int
          1
        end
      end
      def main: Int
        0
      end
    LUMA
    "t005_impl_defines_a_method_twice" => [<<~LUMA, "LUMA-T005"],
      interface I
        def f: Int
      end
      struct P
        x: Int
      end
      impl I for P
        def f: Int
          1
        end
        def f: Int
          2
        end
      end
      def main: Int
        0
      end
    LUMA
    "t005_interface_declares_a_method_twice" => [<<~LUMA, "LUMA-T005"],
      interface I
        def f: Int
        def f: Int
      end
      def main: Int
        0
      end
    LUMA
    "t005_interface_declared_twice" => [<<~LUMA, "LUMA-T005"],
      interface I
        def f: Int
      end
      interface I
        def g: Int
      end
      def main: Int
        0
      end
    LUMA
    "t005_interface_named_like_a_struct" => [<<~LUMA, "LUMA-T005"],
      struct P
        x: Int
      end
      interface P
        def f: Int
      end
      def main: Int
        0
      end
    LUMA
    "t005_interface_signature_declares_self" => [<<~LUMA, "LUMA-T005"],
      interface I
        def f(self: Int): Int
      end
      def main: Int
        0
      end
    LUMA
    "t002_undefined_type_in_an_interface_signature" => [<<~LUMA, "LUMA-T002"],
      interface I
        def f(x: Missing): Int
      end
      def main: Int
        0
      end
    LUMA
    "t067_interface_used_as_a_parameter_type" => [<<~LUMA, "LUMA-T067"],
      interface I
        def f: Int
      end
      def g(x: I): Int
        1
      end
      def main: Int
        0
      end
    LUMA
    "t067_interface_used_as_a_field_type" => [<<~LUMA, "LUMA-T067"],
      interface I
        def f: Int
      end
      struct P
        x: I
      end
      def main: Int
        0
      end
    LUMA
    # --- メソッド呼出しの解決(T066・T002・T001・T009・T007) ---
    "t066_method_is_ambiguous_between_two_interfaces" => [<<~LUMA, "LUMA-T066"],
      interface A
        def m: Int
      end
      interface B
        def m: Int
      end
      struct P
        x: Int
      end
      impl A for P
        def m: Int
          1
        end
      end
      impl B for P
        def m: Int
          2
        end
      end
      def main: Int
        P.new(x: 0).m()
      end
    LUMA
    "t002_type_has_no_such_method" => [<<~LUMA, "LUMA-T002"],
      interface I
        def f: Int
      end
      struct P
        x: Int
      end
      impl I for P
        def f: Int
          1
        end
      end
      def main: Int
        P.new(x: 0).nope()
      end
    LUMA
    "t001_method_call_on_a_struct_without_an_impl" => [<<~LUMA, "LUMA-T001"],
      struct P
        x: Int
      end
      def main: Int
        P.new(x: 0).f()
      end
    LUMA
    "t001_method_call_on_an_int" => [<<~LUMA, "LUMA-T001"],
      def main: Int
        1.f()
      end
    LUMA
    "t009_method_called_with_the_wrong_number_of_arguments" => [<<~LUMA, "LUMA-T009"],
      interface I
        def f(x: Int): Int
      end
      struct P
        x: Int
      end
      impl I for P
        def f(x: Int): Int
          x
        end
      end
      def main: Int
        P.new(x: 0).f(1, 2)
      end
    LUMA
    "t001_method_argument_type_differs" => [<<~LUMA, "LUMA-T001"],
      interface I
        def f(x: Int): Int
      end
      struct P
        x: Int
      end
      impl I for P
        def f(x: Int): Int
          x
        end
      end
      def main: Int
        P.new(x: 0).f(true)
      end
    LUMA
    "t007_method_body_does_not_return_the_declared_type" => [<<~LUMA, "LUMA-T007"],
      interface I
        def f: Int
      end
      struct P
        x: Int
      end
      impl I for P
        def f: Int
          true
        end
      end
      def main: Int
        0
      end
    LUMA
    "t001_method_result_type_is_the_declared_one" => [<<~LUMA, "LUMA-T001"],
      interface I
        def ok: Bool
      end
      struct P
        x: Int
      end
      impl I for P
        def ok: Bool
          true
        end
      end
      def main: Int
        P.new(x: 0).ok() + 1
      end
    LUMA
    # --- 検査の順序: 宣言(署名)→ impl の適合 → ジェネリック関数の本体 → 各関数の本体 ---
    "t064_precedes_a_body_error" => [<<~LUMA, "LUMA-T064"],
      interface I
        def f: Int
      end
      struct P
        x: Int
      end
      impl I for P
      end
      def main: Int
        true + 1
      end
    LUMA
    "t005_duplicate_function_precedes_impl_conformance" => [<<~LUMA, "LUMA-T005"],
      interface I
        def f: Int
      end
      struct P
        x: Int
      end
      impl I for P
      end
      def a: Int
        1
      end
      def a: Int
        2
      end
      def main: Int
        0
      end
    LUMA
    "t046_qualified_call_inside_an_impl_method" => [<<~LUMA, "LUMA-T046"],
      interface I
        def f: Int
      end
      struct P
        x: Int
      end
      impl I for P
        def f: Int
          Foo::bar(1)
        end
      end
      def main: Int
        0
      end
    LUMA
    "t046_qualified_call_inside_a_generic_function" => [<<~LUMA, "LUMA-T046"],
      def g[T](x: T): Int
        Foo::bar(1)
      end
      def main: Int
        0
      end
    LUMA
    "t012_generic_main" => [<<~LUMA, "LUMA-T012"],
      def main[T]: Int
        0
      end
    LUMA
    # --- #80 との統合: do ブロック・関数型が範囲に入ったので、以前の「未対応」は C0 と同じ診断になる ---
    "t044_do_block_on_an_impl_method_call" => [<<~LUMA, "LUMA-T044"],
      interface I
        def f: Int
      end
      struct P
        x: Int
      end
      impl I for P
        def f: Int
          1
        end
      end
      def main: Int
        P.new(x: 0).f() do
          ()
        end
      end
    LUMA
    "t043_function_type_in_an_interface_signature" => [<<~LUMA, "LUMA-T043"]
      interface I
        def f(g: (Int) -> Int): Int
      end
      def main: Int
        0
      end
    LUMA
  }.freeze

  # 範囲外の入力(名前 => [ソース, 「未対応」の表示に含まれる構文の名前])。C1 は未対応と明示して非0で終わる(境界は #79 の範囲外。ADR 0080)。
  UNSUPPORTED = {
    # #80 で defer が範囲に入ったので、impl のメソッドの本体の中の範囲外は、Host の組込み関数で確かめる。
    "host_builtin_inside_an_impl_method" => [<<~LUMA, "組込み関数 close_resource"],
      interface I
        def f: Int
      end
      struct P
        x: Int
      end
      impl I for P
        def f: Int
          close_resource(1)
          1
        end
      end
      def main: Int
        0
      end
    LUMA
    "bounded_type_parameter" => [<<~LUMA, "境界"],
      interface Show
        def show: String
      end
      def f[T: Show](x: T): String
        x.show()
      end
      def main: Int
        0
      end
    LUMA
    "bounded_type_parameter_even_when_unused_or_second" => [<<~LUMA, "境界"],
      interface Show
        def show: String
      end
      def f[A, B: Show](x: A, y: B): String
        y.show()
      end
      def main: Int
        0
      end
    LUMA
    "bounded_inside_an_impl_method" => [<<~LUMA, "境界"],
      interface Show
        def show: String
      end
      struct P
        x: Int
      end
      impl Show for P
        def show[T: Show]: String
          "p"
        end
      end
      def main: Int
        0
      end
    LUMA
    "generic_enum_declaration_is_still_unsupported" => [<<~LUMA, "ジェネリックな enum"],
      enum Box[T]
        Full(T)
        Empty
      end
      def id[T](x: T): T
        x
      end
      def main: Int
        id[Int](1)
      end
    LUMA
    # `g(1) do` は #80 で範囲内になった(型エラー T044 は型検査が後で出す)ので、最初の範囲外は後ろの境界になる。
    "first_unsupported_is_the_bound_after_an_in_scope_block" => [<<~LUMA, "境界"]
      def g(n: Int): Int
        n
      end
      def a: Int
        g(1) do
          ()
        end
      end
      interface Show
        def show: String
      end
      def f[T: Show](x: T): Int
        1
      end
      def main: Int
        0
      end
    LUMA
  }.freeze

  # 範囲内の例(examples/ のうち、この単位の範囲で書かれたもの)。
  IN_SCOPE_FILES = %w[examples/generics.lm examples/interfaces.lm examples/mir_interface.lm].freeze
end
