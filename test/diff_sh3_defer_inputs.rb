# frozen_string_literal: true

# Issue #80(SH3: defer と do ブロック(最小閉包)のコンパイル)の差分テストで使う入力。C0 の `build`(.lbc のバイト列・診断・終了コード)を
# 基準に C1 と比べる。根拠: docs/spec/self_hosting.md 3節・4節・7節 SH3・8節、設計書3.4(defer)・3.6(do ブロック)、ADR 0016(関数型は
# 末尾の仮引数だけ)・0020(defer)・0021(do ブロック・最小閉包)・0050 系の不変条件(#50: ブロックの中の外側ローカルへの代入の型検査)・
# 0079・0088・0093〜0100・0101、lib/luma/typecheck/{defer,blocks,try,statements,expressions}.rb、
# lib/luma/compiler/{blocks,statements}.rb。
# 診断の code の期待値(ERRORS の第2要素)は、C0 の出力をなぞるだけにしないため、C0 の規則(上のファイル)から手で固定している。
# Lumaのソースは `<<~LUMA`(補間のないもの)で、書いたとおりに置く。
module DiffSh3DeferInputs # rubocop:disable Metrics/ModuleLength -- 行数の大半は、検査対象のLumaソースの表(データ)
  # 範囲内で C0 が受理し、警告も出さない入力(名前 => ソース)。.lbc がバイト一致し、stderr は空。
  VALID = {
    # --- defer(ADR 0020): 終了時に逆順。登録は実行時で、本体は登録時のローカルの写しを見る ---
    "df_basic_runs_at_exit" => <<~LUMA,
      def work(acc: Array[Int]): Int
        defer do
          acc.push(1)
        end
        acc.push(0)
        7
      end
      def main: Int
        acc: Array[Int] = []
        r = work(acc)
        r * 100 + acc[0] * 10 + acc[1]
      end
    LUMA
    "df_lifo_three" => <<~LUMA,
      def work(acc: Array[Int]): Int
        defer do
          acc.push(1)
        end
        defer do
          acc.push(2)
        end
        defer do
          acc.push(3)
        end
        0
      end
      def main: Int
        acc: Array[Int] = []
        work(acc)
        acc[0] * 100 + acc[1] * 10 + acc[2]
      end
    LUMA
    "df_runs_on_early_return" => <<~LUMA,
      def work(acc: Array[Int], early: Bool): Int
        defer do
          acc.push(9)
        end
        if early
          return 1
        end
        acc.push(5)
        2
      end
      def main: Int
        a: Array[Int] = []
        b: Array[Int] = []
        work(a, true)
        work(b, false)
        a.len() * 1000 + a[0] * 100 + b.len() * 10 + b[1]
      end
    LUMA
    "df_runs_on_try_early_err" => <<~LUMA,
      def inner(log: Array[Int], fail: Bool): Result[Int, String]
        defer do
          log.push(1)
        end
        if fail
          return Err("bad")
        end
        Ok(40)
      end
      def outer(log: Array[Int], fail: Bool): Result[Int, String]
        defer do
          log.push(2)
        end
        v = try(inner(log, fail))
        Ok(v + 2)
      end
      def main: Int
        log: Array[Int] = []
        r = case outer(log, true)
        in Ok(v)
          v
        in Err(_)
          0 - 1
        end
        log[0] * 100 + log[1] * 10 + r + 1
      end
    LUMA
    "df_registered_in_while_loop" => <<~LUMA,
      def work(acc: Array[Int], n: Int): Int
        i = 0
        while i < n
          defer do
            acc.push(i)
          end
          i = i + 1
        end
        i
      end
      def main: Int
        acc: Array[Int] = []
        r = work(acc, 3)
        r * 1000 + acc[0] * 100 + acc[1] * 10 + acc[2]
      end
    LUMA
    "df_sees_locals_as_of_registration" => <<~LUMA,
      def work(acc: Array[Int], n: Int): Int
        x = n
        defer do
          acc.push(x)
        end
        x = x + 100
        x
      end
      def main: Int
        acc: Array[Int] = []
        r = work(acc, 4)
        r * 1000 + acc[0]
      end
    LUMA
    "df_assigns_outer_local_with_same_type" => <<~LUMA,
      def work(acc: Array[Int]): Int
        total = 1
        defer do
          total = total + 10
          acc.push(total)
        end
        total = total + 1
        total
      end
      def main: Int
        acc: Array[Int] = []
        work(acc) * 100 + acc[0]
      end
    LUMA
    "df_body_declares_its_own_locals" => <<~LUMA,
      def work(acc: Array[Int]): Int
        defer do
          a = 3
          b = a * 2
          acc.push(b)
        end
        c = 1
        c
      end
      def main: Int
        acc: Array[Int] = []
        work(acc) + acc[0] * 10
      end
    LUMA
    "df_empty_body" => <<~LUMA,
      def work: Int
        defer do
        end
        5
      end
      def main: Int
        work()
      end
    LUMA
    "df_in_if_branch_and_unit_function" => <<~LUMA,
      def work(acc: Array[Int], flag: Bool): Unit
        if flag
          defer do
            acc.push(1)
          end
        else
          defer do
            acc.push(2)
          end
        end
        acc.push(0)
      end
      def main: Int
        acc: Array[Int] = []
        work(acc, false)
        acc[0] * 10 + acc[1]
      end
    LUMA
    "df_defer_as_the_last_statement_of_a_unit_function" => <<~LUMA,
      def work(acc: Array[Int]): Unit
        acc.push(0)
        defer do
          acc.push(7)
        end
      end
      def main: Int
        acc: Array[Int] = []
        work(acc)
        acc[0] * 10 + acc[1]
      end
    LUMA
    "df_with_struct_and_enum_state" => <<~LUMA,
      struct Counter
        hits: Array[Int]
      end
      enum Mode
        Fast
        Slow
      end
      def work(c: Counter, m: Mode): Int
        defer do
          c.hits.push(1)
        end
        case m
        in Fast
          10
        in Slow
          20
        end
      end
      def main: Int
        h: Array[Int] = []
        c = Counter.new(hits: h)
        work(c, Slow) + c.hits.len()
      end
    LUMA
    # --- do ブロックと最小閉包(ADR 0021) ---
    "bk_times_accumulates_outer_local" => <<~LUMA,
      def times(n: Int, block: (Int) -> Unit): Unit
        i = 0
        while i < n
          block(i)
          i = i + 1
        end
      end
      def main: Int
        total = 0
        times(4) do |i|
          total = total + i
        end
        total
      end
    LUMA
    "bk_each_over_array" => <<~LUMA,
      def main: Int
        total = 0
        items = [10, 20, 30]
        items.each do |item|
          total = total + item
        end
        total
      end
    LUMA
    "bk_map_like_returns_value" => <<~LUMA,
      def map(xs: Array[Int], n: Int, block: (Int) -> Int): Array[Int]
        out: Array[Int] = []
        i = 0
        while i < n
          out.push(block(xs[i]))
          i = i + 1
        end
        out
      end
      def main: Int
        items = [10, 20, 30]
        doubled = map(items, 3) do |x|
          x * 2
        end
        doubled[0] + doubled[2]
      end
    LUMA
    "bk_no_parameter_block" => <<~LUMA,
      def apply(n: Int, f: () -> Int): Int
        f() + n
      end
      def main: Int
        apply(3) do
          10
        end
      end
    LUMA
    "bk_two_parameter_block" => <<~LUMA,
      def two(a: Int, f: (Int, Int) -> Int): Int
        f(a, a + 1)
      end
      def main: Int
        two(3) do |a, b|
          a * b
        end
      end
    LUMA
    "bk_unit_block_with_empty_body" => <<~LUMA,
      def noop(f: () -> Unit): Unit
        ()
      end
      def main: Int
        noop() do
        end
        1
      end
    LUMA
    "bk_block_over_strings_and_bool" => <<~LUMA,
      def pick(s: String, f: (String) -> Bool): Int
        if f(s)
          1
        else
          0
        end
      end
      def main: Int
        pick("abc") do |t|
          1 < 2
        end
      end
    LUMA
    "bk_block_types_table_order_and_sharing" => <<~LUMA,
      def a(f: (Int) -> Int): Int
        f(1)
      end
      def b(f: (Int, Int) -> Unit): Int
        f(1, 2)
        0
      end
      def c(f: (Int) -> Int): Int
        f(2)
      end
      def main: Int
        x = 0
        b() do |p, q|
          x = x + p + q
        end
        a() do |n|
          n + 1
        end + c() do |n|
          n + 2
        end + x
      end
    LUMA
    "bk_nested_blocks" => <<~LUMA,
      def times(n: Int, block: (Int) -> Unit): Unit
        i = 0
        while i < n
          block(i)
          i = i + 1
        end
      end
      def main: Int
        total = 0
        times(3) do |i|
          times(3) do |j|
            total = total + i * 10 + j
          end
        end
        total
      end
    LUMA
    "bk_each_nested_in_each" => <<~LUMA,
      def main: Int
        total = 0
        xs = [1, 2]
        ys = [10, 20, 30]
        xs.each do |x|
          ys.each do |y|
            total = total + x * y
          end
        end
        total
      end
    LUMA
    "bk_names_made_in_block_do_not_leak" => <<~LUMA,
      def main: Int
        xs = [1, 2, 3]
        xs.each do |x|
          t = x * 2
          u = t + 1
        end
        t = 100
        u = 200
        t + u
      end
    LUMA
    "bk_block_param_named_like_later_local" => <<~LUMA,
      def main: Int
        xs = [1, 2]
        s = 0
        xs.each do |x|
          s = s + x
        end
        x = 40
        s + x
      end
    LUMA
    "bk_each_empty_array_and_growth" => <<~LUMA,
      def main: Int
        empty: Array[Int] = []
        n = 0
        empty.each do |x|
          n = n + 1
        end
        xs = [1]
        xs.each do |x|
          if xs.len() < 4
            xs.push(x + 1)
          end
        end
        n * 100 + xs.len()
      end
    LUMA
    "bk_block_called_twice_in_expression" => <<~LUMA,
      def twice(f: (Int) -> Int): Int
        f(1) + f(2)
      end
      def main: Int
        twice() do |n|
          n * 10
        end
      end
    LUMA
    "bk_block_in_while_loop" => <<~LUMA,
      def each_to(n: Int, f: (Int) -> Unit): Unit
        i = 0
        while i < n
          f(i)
          i = i + 1
        end
      end
      def main: Int
        sum = 0
        k = 0
        while k < 3
          each_to(k + 1) do |i|
            sum = sum + i + 1
          end
          k = k + 1
        end
        sum
      end
    LUMA
    "bk_block_with_if_value_and_case" => <<~LUMA,
      enum Sign
        Pos
        Neg
      end
      def sign_of(n: Int): Sign
        if n < 0
          Neg
        else
          Pos
        end
      end
      def apply(n: Int, f: (Int) -> Int): Int
        f(n)
      end
      def main: Int
        a = apply(5) do |x|
          if x > 3
            1
          else
            2
          end
        end
        b = apply(0 - 5) do |x|
          case sign_of(x)
          in Pos
            10
          in Neg
            20
          end
        end
        a + b
      end
    LUMA
    "bk_block_calls_functions_and_try_free_result" => <<~LUMA,
      def double(n: Int): Int
        n * 2
      end
      def conv(n: Int, f: (Int) -> Result[Int, String]): Result[Int, String]
        f(n)
      end
      def main: Int
        r = conv(4) do |x|
          if x > 3
            Ok(double(x))
          else
            Err("small")
          end
        end
        case r
        in Ok(v)
          v
        in Err(_)
          0
        end
      end
    LUMA
    "bk_block_with_generic_types_in_signature" => <<~LUMA,
      def look(m: Map[String, Int], f: (Option[Int], Array[String]) -> Int): Int
        f(m.get("a"), m.keys())
      end
      def main: Int
        m = Map[String, Int]()
        m.set("a", 3)
        look(m) do |o, xs|
          case o
          in Some(v)
            v
          in None
            0
          end
        end
      end
    LUMA
    "bk_block_parameter_never_called" => <<~LUMA,
      def ignore(f: (Int) -> Int): Int
        7
      end
      def main: Int
        ignore() do |x|
          x
        end
      end
    LUMA
    "bk_argument_evaluation_before_block" => <<~LUMA,
      def f(a: Int, b: Int, g: (Int) -> Int): Int
        g(a * 10 + b)
      end
      def main: Int
        s = 1
        f(s + 1, s + 2) do |v|
          v + s
        end
      end
    LUMA
    "bk_defer_in_function_that_takes_a_block" => <<~LUMA,
      def run(acc: Array[Int], f: (Int) -> Unit): Int
        defer do
          acc.push(99)
        end
        f(1)
        f(2)
        0
      end
      def main: Int
        acc: Array[Int] = []
        run(acc) do |x|
          acc.push(x)
        end
        acc[0] * 10000 + acc[1] * 100 + acc[2]
      end
    LUMA
    "bk_each_over_struct_and_string_arrays" => <<~LUMA,
      struct P
        x: Int
      end
      def main: Int
        ps = [P.new(x: 1), P.new(x: 2)]
        names = ["a", "bc"]
        n = 0
        ps.each do |p|
          n = n + p.x
        end
        names.each do |s|
          n = n + 10
        end
        n
      end
    LUMA
    "bk_block_result_of_each_is_unit_value" => <<~LUMA,
      def main: Int
        xs = [1, 2]
        u = xs.each do |x|
          ()
        end
        0
      end
    LUMA
    "bk_assign_outer_local_first_assigned_before_block" => <<~LUMA,
      def main: Int
        last = 0
        xs = [3, 4, 5]
        xs.each do |x|
          last = x
        end
        last
      end
    LUMA
    "bk_block_in_defer_body" => <<~LUMA,
      def work(src: Array[Int], out: Array[Int]): Int
        defer do
          src.each do |x|
            out.push(x + 100)
          end
        end
        src.push(1)
        0
      end
      def main: Int
        src: Array[Int] = [5]
        out: Array[Int] = []
        work(src, out)
        out[0] * 1000 + out[1] + out.len() * 10
      end
    LUMA
    "bk_block_uses_enclosing_function_parameter" => <<~LUMA,
      def go(base: Int, f: (Int) -> Int): Int
        f(base)
      end
      def outer(k: Int): Int
        go(k) do |v|
          v + k
        end
      end
      def main: Int
        outer(5)
      end
    LUMA
    "bk_return_and_defer_after_a_block_are_allowed" => <<~LUMA,
      def work(acc: Array[Int]): Int
        xs = [1]
        xs.each do |x|
          acc.push(x)
        end
        defer do
          acc.push(2)
        end
        if acc.len() > 0
          return 5
        end
        6
      end
      def main: Int
        acc: Array[Int] = []
        work(acc)
      end
    LUMA
    "bk_block_value_and_arguments_use_the_expected_type" => <<~LUMA,
      def f(n: Int, g: (Option[Int]) -> Option[Int]): Int
        case g(None)
        in Some(v)
          v + n
        in None
          n
        end
      end
      def main: Int
        f(1) do |o|
          None
        end
      end
    LUMA
    "bk_block_parameter_types_come_from_the_function_type" => <<~LUMA,
      def f(g: (Array[Int], Bool) -> Int): Int
        g([1, 2, 3], true)
      end
      def main: Int
        f() do |xs, flag|
          if flag
            xs.len()
          else
            0
          end
        end
      end
    LUMA
    "bk_function_with_a_block_parameter_never_given_a_block" => <<~LUMA,
      def ignore(f: (Int) -> Int): Int
        7
      end
      def main: Int
        0
      end
    LUMA
    # --- #79 との統合: ジェネリック関数(以前は範囲外)と defer・do ブロックの組合せ ---
    "df_integ_generic_function_taking_a_block" => <<~LUMA,
      def each_item[T](xs: Array[T], f: (T) -> Unit): Unit
        ()
      end
      def main: Int
        0
      end
    LUMA
    "df_integ_generic_module_function_before_a_block" => <<~LUMA
      module M
        def id[T](x: T): T
          x
        end
      end
      def main: Int
        [1].each do |x|
          ()
        end
        0
      end
    LUMA
  }.freeze

  # 範囲内で、実行すると trap する入力(.lbc は C0 とバイト一致し、`exec` の結果と終了コードも同じ)。
  VALID_TRAPS = {
    "trap_division_in_block" => <<~LUMA,
      def main: Int
        xs = [1, 0]
        total = 0
        xs.each do |x|
          total = total + 10 / x
        end
        total
      end
    LUMA
    "trap_index_in_defer_body" => <<~LUMA,
      def work(acc: Array[Int]): Int
        defer do
          acc.push(acc[5])
        end
        1
      end
      def main: Int
        acc: Array[Int] = []
        work(acc)
      end
    LUMA
    "trap_after_defer_registered" => <<~LUMA,
      def work(acc: Array[Int], d: Int): Int
        defer do
          acc.push(1)
        end
        10 / d
      end
      def main: Int
        acc: Array[Int] = []
        work(acc, 0)
      end
    LUMA
    "trap_in_user_block_called_from_function" => <<~LUMA
      def call(f: (Int) -> Int): Int
        f(1)
      end
      def main: Int
        call() do |x|
          x / 0
        end
      end
    LUMA
  }.freeze

  EXEC = (%w[df_basic_runs_at_exit df_lifo_three df_runs_on_early_return df_runs_on_try_early_err
             df_registered_in_while_loop df_sees_locals_as_of_registration df_assigns_outer_local_with_same_type
             df_in_if_branch_and_unit_function bk_times_accumulates_outer_local bk_each_over_array
             bk_map_like_returns_value bk_two_parameter_block bk_nested_blocks bk_block_types_table_order_and_sharing
             bk_each_empty_array_and_growth
             bk_defer_in_function_that_takes_a_block bk_block_in_defer_body bk_block_with_if_value_and_case] +
          %w[trap_division_in_block trap_index_in_defer_body trap_after_defer_registered
             trap_in_user_block_called_from_function]).freeze

  TRAPS = %w[trap_division_in_block trap_index_in_defer_body trap_after_defer_registered
             trap_in_user_block_called_from_function].freeze

  # 警告つきで C0 が受理する入力(名前 => [ソース, 警告の code])。stderr の警告も、.lbc も、C0 と一致する。
  WARNINGS = {
    "w003_block_parameter_hides_a_local" => [<<~LUMA, "LUMA-W003"],
      def main: Int
        x = 100
        total = 0
        [1, 2].each do |x|
          total = total + x
        end
        total + x
      end
    LUMA
    "w003_second_block_parameter_hides_a_local" => [<<~LUMA, "LUMA-W003"]
      def two(f: (Int, Int) -> Int): Int
        f(1, 2)
      end
      def main: Int
        b = 5
        two() do |a, b|
          a + b
        end
      end
    LUMA
  }.freeze

  # C0 が診断(エラー)にする入力(名前 => [ソース, 期待する診断の code])。stderr は最初の診断1つで、終了コードは2、.lbc は作らない。
  # code は C0 の規則(typecheck/{defer,blocks,try,statements,expressions}.rb、type_checker.rb、instantiation.rb)から手で固定した。
  ERRORS = {
    # --- defer(T027・T028・T029・T040・T041) ---
    "t029_defer_outside_a_function" => [<<~LUMA, "LUMA-T029"],
      if true
        defer do
          ()
        end
      end
    LUMA
    "t029_defer_nested_in_defer" => [<<~LUMA, "LUMA-T029"],
      def main: Int
        defer do
          defer do
            ()
          end
        end
        0
      end
    LUMA
    "t041_defer_inside_a_do_block" => [<<~LUMA, "LUMA-T041"],
      def main: Int
        xs = [1]
        xs.each do |x|
          defer do
            ()
          end
        end
        0
      end
    LUMA
    "t028_return_in_defer_body" => [<<~LUMA, "LUMA-T028"],
      def main: Int
        defer do
          return 1
        end
        0
      end
    LUMA
    "t040_try_in_defer_body" => [<<~LUMA, "LUMA-T040"],
      def f: Result[Int, String]
        Ok(1)
      end
      def g: Result[Int, String]
        defer do
          v = try(f())
        end
        Ok(0)
      end
      def main: Int
        0
      end
    LUMA
    "t027_defer_body_is_not_unit" => [<<~LUMA, "LUMA-T027"],
      def main: Int
        defer do
          1 + 2
        end
        0
      end
    LUMA
    "t004_defer_assigns_wrong_type_to_outer_local" => [<<~LUMA, "LUMA-T004"],
      def main: Int
        total = 0
        defer do
          total = "s"
        end
        0
      end
    LUMA
    "t002_defer_reads_a_name_assigned_only_later" => [<<~LUMA, "LUMA-T002"],
      def main: Int
        defer do
          y = later + 1
        end
        later = 1
        0
      end
    LUMA
    "t003_defer_reads_a_name_assigned_on_one_path" => [<<~LUMA, "LUMA-T003"],
      def main: Int
        c = true
        if c
          y = 1
        end
        defer do
          z = y
        end
        0
      end
    LUMA
    "t002_defer_body_names_do_not_escape" => [<<~LUMA, "LUMA-T002"],
      def main: Int
        defer do
          q = 1
        end
        q
      end
    LUMA
    # --- do ブロックと関数型(T001・T002・T003・T004・T005・T009・T020・T042・T043・T044) ---
    "t042_return_in_do_block" => [<<~LUMA, "LUMA-T042"],
      def main: Int
        xs = [1]
        xs.each do |x|
          return x
        end
        0
      end
    LUMA
    "t020_try_in_do_block" => [<<~LUMA, "LUMA-T020"],
      def f: Result[Int, String]
        Ok(1)
      end
      def g: Result[Int, String]
        xs = [1]
        xs.each do |x|
          v = try(f())
        end
        Ok(0)
      end
      def main: Int
        0
      end
    LUMA
    "t043_function_type_in_the_first_of_two_parameters" => [<<~LUMA, "LUMA-T043"],
      def f(a: (Int) -> Int, b: Int): Int
        b
      end
      def main: Int
        0
      end
    LUMA
    "t043_function_type_as_return_type" => [<<~LUMA, "LUMA-T043"],
      def f: (Int) -> Int
        0
      end
      def main: Int
        0
      end
    LUMA
    "t043_function_type_as_local_annotation" => [<<~LUMA, "LUMA-T043"],
      def main: Int
        x: (Int) -> Int = 0
        0
      end
    LUMA
    "t043_function_type_as_struct_field" => [<<~LUMA, "LUMA-T043"],
      struct S
        f: (Int, Bool) -> Array[Int]
      end
      def main: Int
        0
      end
    LUMA
    "t043_function_type_inside_array_type" => [<<~LUMA, "LUMA-T043"],
      def f(xs: Array[(Int) -> Int]): Int
        0
      end
      def main: Int
        0
      end
    LUMA
    "t043_function_type_nested_in_function_type" => [<<~LUMA, "LUMA-T043"],
      def f(g: ((Int) -> Int) -> Int): Int
        0
      end
      def main: Int
        0
      end
    LUMA
    "t043_block_parameter_read_as_a_value" => [<<~LUMA, "LUMA-T043"],
      def f(g: (Int) -> Int): Int
        h = g
        0
      end
      def main: Int
        0
      end
    LUMA
    "t043_block_parameter_assigned" => [<<~LUMA, "LUMA-T043"],
      def f(g: (Int) -> Int): Int
        g = 1
        0
      end
      def main: Int
        0
      end
    LUMA
    "t043_block_parameter_passed_as_an_argument" => [<<~LUMA, "LUMA-T043"],
      def h(n: Int): Int
        n
      end
      def f(g: (Int) -> Int): Int
        h(g)
      end
      def main: Int
        0
      end
    LUMA
    "t044_block_given_to_a_function_without_a_block_parameter" => [<<~LUMA, "LUMA-T044"],
      def f(n: Int): Int
        n
      end
      def main: Int
        f(1) do
          ()
        end
      end
    LUMA
    "t044_function_needs_a_block" => [<<~LUMA, "LUMA-T044"],
      def f(n: Int, g: (Int) -> Int): Int
        g(n)
      end
      def main: Int
        f(1)
      end
    LUMA
    "t044_constructor_given_a_block" => [<<~LUMA, "LUMA-T044"],
      def main: Int
        x = Some(1) do
          ()
        end
        0
      end
    LUMA
    "t044_map_constructor_given_a_block" => [<<~LUMA, "LUMA-T044"],
      def main: Int
        m = Map[Int, Int]() do
          ()
        end
        0
      end
    LUMA
    "t044_array_push_given_a_block" => [<<~LUMA, "LUMA-T044"],
      def main: Int
        xs = [1]
        xs.push(2) do
          ()
        end
        0
      end
    LUMA
    "t044_map_method_given_a_block" => [<<~LUMA, "LUMA-T044"],
      def main: Int
        m = Map[Int, Int]()
        m.len() do
          ()
        end
      end
    LUMA
    "t044_each_without_a_block" => [<<~LUMA, "LUMA-T044"],
      def main: Int
        xs = [1]
        xs.each()
        0
      end
    LUMA
    "t044_block_parameter_invoked_with_a_block" => [<<~LUMA, "LUMA-T044"],
      def f(g: (Int) -> Int): Int
        g(1) do
          ()
        end
      end
      def main: Int
        0
      end
    LUMA
    "t009_block_takes_fewer_parameters_than_the_function_type" => [<<~LUMA, "LUMA-T009"],
      def f(g: (Int, Int) -> Int): Int
        g(1, 2)
      end
      def main: Int
        f() do |a|
          a
        end
      end
    LUMA
    "t009_each_block_with_two_parameters" => [<<~LUMA, "LUMA-T009"],
      def main: Int
        xs = [1]
        xs.each do |a, b|
          ()
        end
        0
      end
    LUMA
    "t009_each_given_an_argument" => [<<~LUMA, "LUMA-T009"],
      def main: Int
        xs = [1]
        xs.each(1) do |x|
          ()
        end
        0
      end
    LUMA
    "t009_block_invocation_with_wrong_argument_count" => [<<~LUMA, "LUMA-T009"],
      def f(g: (Int, Int) -> Int): Int
        g(1)
      end
      def main: Int
        0
      end
    LUMA
    "t009_function_argument_count_excludes_the_block" => [<<~LUMA, "LUMA-T009"],
      def f(a: Int, g: (Int) -> Int): Int
        g(a)
      end
      def main: Int
        f(1, 2) do |x|
          x
        end
      end
    LUMA
    "t005_duplicate_block_parameter" => [<<~LUMA, "LUMA-T005"],
      def f(g: (Int, Int) -> Int): Int
        g(1, 2)
      end
      def main: Int
        f() do |a, a|
          a
        end
      end
    LUMA
    "t001_block_value_has_the_wrong_type" => [<<~LUMA, "LUMA-T001"],
      def f(g: (Int) -> Int): Int
        g(1)
      end
      def main: Int
        f() do |x|
          "s"
        end
      end
    LUMA
    "t001_block_argument_has_the_wrong_type" => [<<~LUMA, "LUMA-T001"],
      def f(g: (Int) -> Int): Int
        g(true)
      end
      def main: Int
        0
      end
    LUMA
    "t001_explicit_argument_has_the_wrong_type_before_a_block" => [<<~LUMA, "LUMA-T001"],
      def f(a: Int, g: (Int) -> Int): Int
        g(a)
      end
      def main: Int
        f("x") do |v|
          v
        end
      end
    LUMA
    "t004_block_assigns_wrong_type_to_outer_local" => [<<~LUMA, "LUMA-T004"],
      def main: Int
        total = 0
        xs = [1]
        xs.each do |x|
          total = "s"
        end
        total
      end
    LUMA
    "t004_block_assigns_wrong_type_in_a_user_block" => [<<~LUMA, "LUMA-T004"],
      def times(n: Int, block: (Int) -> Unit): Unit
        block(n)
      end
      def main: Int
        flag = true
        times(2) do |i|
          flag = i
        end
        0
      end
    LUMA
    "t002_names_made_in_a_block_do_not_escape" => [<<~LUMA, "LUMA-T002"],
      def main: Int
        xs = [1]
        xs.each do |x|
          t = x
        end
        t
      end
    LUMA
    "t002_block_parameter_does_not_escape" => [<<~LUMA, "LUMA-T002"],
      def main: Int
        xs = [1]
        xs.each do |x|
          ()
        end
        x
      end
    LUMA
    "t003_block_reads_a_name_assigned_on_one_path" => [<<~LUMA, "LUMA-T003"],
      def main: Int
        c = true
        if c
          y = 1
        end
        xs = [1]
        xs.each do |x|
          z = y
        end
        0
      end
    LUMA
    "t002_undefined_function_given_a_block" => [<<~LUMA, "LUMA-T002"],
      def main: Int
        nope(1) do |x|
          x
        end
      end
    LUMA
    "t002_assignment_inside_a_block_is_not_visible_afterwards" => [<<~LUMA, "LUMA-T002"],
      def main: Int
        xs = [1]
        xs.each do |x|
          later = x
        end
        later + 1
      end
    LUMA
    "t003_defer_assignment_does_not_count_afterwards" => [<<~LUMA, "LUMA-T003"],
      def main: Int
        c = true
        if c
          y = 1
        end
        defer do
          y = 2
        end
        z = y
        0
      end
    LUMA
    "t003_block_assignment_does_not_count_afterwards" => [<<~LUMA, "LUMA-T003"],
      def main: Int
        c = true
        if c
          y = 1
        end
        xs = [1]
        xs.each do |x|
          y = 2
        end
        z = y
        0
      end
    LUMA
    "t001_block_value_error_points_at_the_last_statement" => [<<~LUMA, "LUMA-T001"],
      def f(g: (Int) -> Int): Int
        g(1)
      end
      def main: Int
        f() do |x|
          y = x + 1
          z = y * 2
          "last"
        end
      end
    LUMA
    "t027_defer_body_error_points_at_the_last_statement" => [<<~LUMA, "LUMA-T027"],
      def main: Int
        defer do
          a = 1
          b = a + 2
          b
        end
        0
      end
    LUMA
    "t001_each_result_is_unit" => [<<~LUMA, "LUMA-T001"],
      def main: Int
        xs = [1]
        n: Int = xs.each do |x|
          ()
        end
        0
      end
    LUMA
    "t005_block_parameter_is_a_constructor_name" => [<<~LUMA, "LUMA-T005"],
      def f(g: (Int) -> Int): Int
        g(1)
      end
      def main: Int
        f() do |Some|
          1
        end
      end
    LUMA
    "t046_qualified_call_inside_a_call_block" => [<<~LUMA, "LUMA-T046"],
      def f(g: (Int) -> Int): Int
        g(1)
      end
      def main: Int
        f() do |x|
          Nope::g(x)
        end
      end
    LUMA
    "t046_qualified_call_inside_an_each_block" => [<<~LUMA, "LUMA-T046"],
      def main: Int
        [1].each do |x|
          Nope::g(x)
        end
        0
      end
    LUMA
    "t046_qualified_call_inside_a_defer_body" => [<<~LUMA, "LUMA-T046"],
      def main: Int
        defer do
          Nope::g(1)
        end
        0
      end
    LUMA
    "t012_main_with_a_block_parameter" => [<<~LUMA, "LUMA-T012"],
      def main(g: () -> Int): Int
        g()
      end
    LUMA
    "order_signature_t043_wins_over_an_earlier_body_error" => [<<~LUMA, "LUMA-T043"],
      def a: Int
        1 + true
      end
      def b(f: (Int) -> Int, n: Int): Int
        n
      end
      def main: Int
        0
      end
    LUMA
    "order_return_in_block_is_t042_before_the_value_error" => [<<~LUMA, "LUMA-T042"]
      def main: Int
        xs = [1]
        xs.each do |x|
          return "s"
        end
        0
      end
    LUMA
  }.freeze

  # 範囲外(C1 が「未対応」と表示して非0。名前 => [ソース, 表示に含まれる最初の範囲外の構文の名前])。defer・do ブロック自体は範囲内。
  UNSUPPORTED = {
    "host_builtin_inside_a_defer_body" => [<<~LUMA, "組込み関数 close_resource"],
      def main: Int
        h = 1
        defer do
          close_resource(h)
        end
        0
      end
    LUMA
    "host_builtin_inside_a_do_block" => [<<~LUMA, "組込み関数 open_resource"],
      def main: Int
        xs = [1]
        xs.each do |x|
          open_resource("x")
          ()
        end
        0
      end
    LUMA
    "host_builtin_only_in_a_call_block" => [<<~LUMA, "組込み関数 close_resource"],
      def f(a: Int, g: (Int) -> Int): Int
        g(a)
      end
      def main: Int
        f(1) do |v|
          close_resource(v)
          1
        end
      end
    LUMA
    "host_builtin_only_in_a_map_constructor_block" => [<<~LUMA, "組込み関数 open_resource"],
      def main: Int
        m = Map[Int, Int]() do
          open_resource("x")
          ()
        end
        0
      end
    LUMA
    "first_unsupported_is_in_source_order_inside_a_block_call" => [<<~LUMA, "組込み関数 open_resource"]
      def f(a: Int, g: (Int) -> Int): Int
        g(a)
      end
      def main: Int
        f(open_resource("x")) do |v|
          close_resource(v)
          1
        end
      end
    LUMA
  }.freeze

  # 範囲内の例(examples/ のうち、この単位の範囲で書かれたもの)。`examples/defer.lm`・`examples/mir_defer.lm` は Host の組込み
  # (open_resource・close_resource)を使うので範囲外。
  IN_SCOPE_FILES = %w[examples/blocks.lm].freeze
end
