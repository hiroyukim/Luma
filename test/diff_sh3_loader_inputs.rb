# frozen_string_literal: true

# Issue #78(SH3: Loader・Resolver: module・require・名前解決 `A::b`・複数ファイルの決定的な展開順)の差分テストで使う入力。C0 の `build`
# (.lbc のバイト列・診断・終了コード)を基準に C1 と比べる。根拠: docs/spec/self_hosting.md 3節(決定的な出力。複数ファイルの関数表の
# 順序は Loader の展開順)・4節・7節 SH3・8節、ADR 0023(module・名前解決)・0024(require・循環・展開順)・0025(名前空間・prelude)・
# 0088・0093・0100・0102、lib/luma/{loader,resolver,resolver_names}.rb(規則)。
# 入力は「プロジェクト」(ファイル名 => 本文)で、入口は main.lm。ファイルはテストが一時ディレクトリに書く。診断の code の期待値(ERRORS の
# 第2要素)は、C0 の出力をなぞるだけにしないため、C0 の規則(上のファイル・ADR 0024 の表)から手で固定している。
module DiffSh3LoaderInputs # rubocop:disable Metrics/ModuleLength -- 行数の大半は、検査対象のLumaソースの表(データ)
  # rubocop:disable Layout/LineLength -- 行の長さの大半は、検査対象のLumaソースを1行で書いた表(データ)
  MAIN_INT = "def main: Int\n  1\nend\n"

  # 範囲内で C0 が受理し、警告も出さない入力(名前 => { ファイル名 => 本文 })。.lbc がバイト一致し、stderr は空。
  VALID = {
    # --- module(単一ファイル。ADR 0023) ---
    "mod_basic_qualified_call" => { "main.lm" => <<~LUMA },
      module Geometry
        def square(x: Int): Int
          x * x
        end
      end
      def main: Int
        Geometry::square(7)
      end
    LUMA
    "mod_local_call_prefers_the_module_function" => { "main.lm" => <<~LUMA },
      module Geometry
        def square(x: Int): Int
          x * x
        end

        def hyp2(a: Int, b: Int): Int
          square(a) + square(b)
        end
      end
      def square(x: Int): Int
        x + 1000
      end
      def main: Int
        Geometry::hyp2(3, 4) + square(1)
      end
    LUMA
    "mod_table_order_follows_declaration_order" => { "main.lm" => <<~LUMA },
      def first: Int
        1
      end
      module B
        def b2: Int
          2
        end

        def b1: Int
          1
        end
      end
      def middle: Int
        3
      end
      module A
        def a1: Int
          B::b2() + B::b1()
        end
      end
      def main: Int
        first() + middle() + A::a1()
      end
    LUMA
    "mod_nested_name_with_colons" => { "main.lm" => <<~LUMA },
      module Std::Num
        def twice(x: Int): Int
          x + x
        end

        def four(x: Int): Int
          twice(twice(x))
        end
      end
      def main: Int
        Std::Num.four(3) + Std::Num.twice(1)
      end
    LUMA
    "mod_function_named_like_a_builtin_is_resolved_first" => { "main.lm" => <<~LUMA },
      module M
        def byte_length(x: Int): Int
          x + 1
        end

        def f(x: Int): Int
          byte_length(x)
        end
      end
      def main: Int
        M::f(1) + byte_length(to_bytes("ab"))
      end
    LUMA
    "mod_module_with_structs_and_enums_around" => { "main.lm" => <<~LUMA },
      struct P
        x: Int
        y: Int
      end
      enum Dir
        Up
        Down
      end
      module Geo
        def sum(p: P): Int
          p.x + p.y
        end

        def sign(d: Dir): Int
          case d
          in Up
            1
          in Down
            0 - 1
          end
        end
      end
      def main: Int
        Geo::sum(P.new(x: 3, y: 4)) + Geo::sign(Down)
      end
    LUMA
    "mod_two_modules_may_share_function_names" => { "main.lm" => <<~LUMA },
      module A
        def f: Int
          1
        end
      end
      module B
        def f: Int
          2
        end
      end
      def f: Int
        3
      end
      def main: Int
        A::f() * 100 + B::f() * 10 + f()
      end
    LUMA
    # モジュールの中の呼出しは `one()`(解決で `Std::Num::one` になる)、外からは `Std::Num.one()`(`.` 区切り。解決で `Std::Num::one`)。
    # 解決を飛ばす位置があれば、型検査が未定義の関数(T002)にするので、C0 と食い違う。
    "mod_calls_in_every_expression_position" => { "main.lm" => <<~LUMA },
      module Std::Num
        def one: Int
          1
        end

        def pick(xs: Array[Int]): Int
          xs[one()] + 0
        end

        def all(n: Int): Int
          xs = [one(), 1 + one(), 3]
          total = 0
          i = 0
          while i < one() + 2
            total = total + one()
            i = i + 1
          end
          s = "v=\#{one()}"
          if one() == 1 && xs.len() == 3
            total = total + pick(xs) + bytesize(s)
          else
            total = total + one()
          end
          total + n
        end
      end
      def main: Int
        Std::Num.all(Std::Num.one()) + 3 + Std::Num.one()
      end
    LUMA
    # #80 の defer・do ブロック(NDefer・NDoBlock)の中の、モジュールの中の呼出しも `Module::f` になる(ADR 0102 決定1)。
    "mod_calls_inside_defer_and_do_blocks" => { "main.lm" => <<~LUMA },
      module M
        def inc(n: Int): Int
          n + 1
        end
        def twice(x: Int, g: (Int) -> Int): Int
          g(g(x))
        end
        def run: Int
          defer do
            k = inc(1)
            ()
          end
          twice(1) do |v|
            inc(v)
          end
        end
      end
      def main: Int
        M::run()
      end
    LUMA
    "mod_calls_in_statements_and_patterns" => { "main.lm" => <<~LUMA },
      struct P
        x: Int
        y: Int
      end
      module Std::Geo
        def one: Int
          1
        end

        def mk(n: Int): P
          P.new(x: one() + n, y: one())
        end

        def opt(n: Int): Option[Int]
          if n > one()
            Some(one())
          else
            None
          end
        end

        def pick(n: Int): Int
          case opt(n)
          in Some(v)
            v + one()
          else
            one()
          end
        end

        def neg(n: Int): Int
          -one() + n
        end

        def early(n: Int): Int
          if n > 0
            return one() + n
          end
          k: Int = one()
          k = k + neg(n)
          k
        end

        def half(n: Int): Result[Int, String]
          if n < 0
            Err("neg")
          else
            Ok(n / 2)
          end
        end

        def both(a: Int): Result[Int, String]
          x = try(half(a))
          Ok(x + one())
        end

        def total(xs: Array[Int]): Int
          xs.push(one())
          xs.len() + mk(2).x + xs[one()]
        end
      end
      def main: Int
        xs = [1, 2, 3]
        r = case Std::Geo.both(8)
        in Ok(v)
          v
        in Err(_)
          0
        end
        r + Std::Geo.total(xs) + Std::Geo.early(Std::Geo.one()) + Std::Geo.pick(0 - Std::Geo.one()) + Std::Geo.mk(1).y
      end
    LUMA
    "mod_prelude_puts_alias_resolves_to_std_io_module" => { "main.lm" => <<~LUMA },
      module Std::IO
        def puts(value: String): Unit
          ()
        end
      end
      def main: Int
        puts("hi")
        1
      end
    LUMA
    "mod_top_level_puts_wins_over_the_alias" => { "main.lm" => <<~LUMA },
      module Std::IO
        def puts(value: String): Int
          1
        end
      end
      def puts(value: String): Int
        2
      end
      def main: Int
        puts("x") + Std::IO.puts("y")
      end
    LUMA
    "mod_method_call_and_try_over_module_results" => { "main.lm" => <<~LUMA },
      module R
        def half(n: Int): Result[Int, String]
          if n < 0
            Err("neg")
          else
            Ok(n / 2)
          end
        end

        def both(a: Int, b: Int): Result[Int, String]
          x = try(R::half(a))
          y = try(half(b))
          Ok(x + y)
        end
      end
      def main: Int
        case R::both(10, 4)
        in Ok(v)
          v
        in Err(_)
          0
        end
      end
    LUMA
    # --- require(複数ファイル。ADR 0024) ---
    "req_basic_two_files" => {
      "main.lm" => "require \"lib/util\"\ndef main: Int\n  Util::twice(21)\nend\n",
      "lib/util.lm" => "module Util\n  def twice(x: Int): Int\n    x + x\n  end\nend\n"
    },
    "req_nested_requires_use_the_project_root" => {
      "main.lm" => "require \"lib/shapes\"\ndef main: Int\n  Shapes::area(3, 4)\nend\n",
      "lib/shapes.lm" => "require \"lib/util\"\nmodule Shapes\n  def area(w: Int, h: Int): Int\n    " \
                         "Util::twice(w * h) / 2 + 1\n  end\nend\n",
      "lib/util.lm" => "module Util\n  def twice(x: Int): Int\n    x + x\n  end\nend\n"
    },
    "req_expansion_order_is_depth_first_in_require_position" => {
      "main.lm" => "def m1: Int\n  1\nend\nrequire \"a\"\ndef m2: Int\n  2\nend\nrequire \"b\"\n" \
                   "def main: Int\n  A::f() + B::g() + C::h() + m1() + m2()\nend\n",
      "a.lm" => "def a_first: Int\n  10\nend\nrequire \"c\"\nmodule A\n  def f: Int\n    C::h() + a_first()\n  end\nend\n",
      "b.lm" => "module B\n  def g: Int\n    20\n  end\nend\ndef b_last: Int\n  30\nend\n",
      "c.lm" => "module C\n  def h: Int\n    40\n  end\nend\n"
    },
    "req_diamond_dependency_is_loaded_once" => {
      "main.lm" => "require \"left\"\nrequire \"right\"\ndef main: Int\n  Left::f() + Right::g()\nend\n",
      "left.lm" => "require \"base\"\nmodule Left\n  def f: Int\n    Base::v()\n  end\nend\n",
      "right.lm" => "require \"base\"\nmodule Right\n  def g: Int\n    Base::v() + 1\n  end\nend\n",
      "base.lm" => "module Base\n  def v: Int\n    5\n  end\nend\n"
    },
    "req_same_file_required_twice_in_one_file" => {
      "main.lm" => "require \"u\"\nrequire \"u\"\ndef main: Int\n  U::one()\nend\n",
      "u.lm" => "module U\n  def one: Int\n    1\n  end\nend\n"
    },
    "req_unused_library_is_still_part_of_the_program" => {
      "main.lm" => "require \"u\"\ndef main: Int\n  7\nend\n",
      "u.lm" => "def unused(x: Int): Int\n  x\nend\nmodule U\n  def one: Int\n    1\n  end\nend\n"
    },
    "req_library_structs_and_enums_are_shared" => {
      "main.lm" => "require \"types\"\ndef main: Int\n  Geo::sum(P.new(x: 1, y: 2))\nend\n",
      "types.lm" => "struct P\n  x: Int\n  y: Int\nend\nmodule Geo\n  def sum(p: P): Int\n    p.x + p.y\n  end\nend\n"
    },
    "req_library_in_a_deeper_directory" => {
      "main.lm" => "require \"a/b/c\"\ndef main: Int\n  C::v()\nend\n",
      "a/b/c.lm" => "module C\n  def v: Int\n    9\n  end\nend\n"
    },
    "req_require_after_definitions_and_between_modules" => {
      "main.lm" => "module Local\n  def f: Int\n    1\n  end\nend\nrequire \"u\"\nmodule Other\n  def g: Int\n    U::one() + Local::f()\n  " \
                   "end\nend\ndef main: Int\n  Other::g()\nend\n",
      "u.lm" => "module U\n  def one: Int\n    1\n  end\nend\n"
    },
    "req_library_main_is_the_entry_main" => {
      "main.lm" => "require \"lib\"\n",
      "lib.lm" => "def main: Int\n  4\nend\n"
    },
    "req_std_error_struct_and_enum" => {
      "main.lm" => "require \"std/error\"\ndef main: Int\n  e = Error.new(kind: Failed, message: \"x\")\n  bytesize(e.message)\nend\n"
    },
    "req_std_bytes_module" => {
      "main.lm" => "require \"std/bytes\"\ndef main: Int\n  b = to_bytes(\"abc\")\n  Std::Bytes.get(b, 1) + Std::Bytes.length(b)\nend\n"
    },
    "req_std_text_parse_int" => {
      "main.lm" => "require \"std/text\"\ndef main: Int\n  case Std::Text.parse_int(\"42\")\n  in Some(v)\n    v\n  in None\n    0\n  end\nend\n"
    },
    "req_std_and_project_libraries_together" => {
      "main.lm" => "require \"std/bytes\"\nrequire \"util\"\ndef main: Int\n  Util::len(to_bytes(\"hello\"))\nend\n",
      "util.lm" => "require \"std/bytes\"\nmodule Util\n  def len(b: Bytes): Int\n    Std::Bytes.length(b)\n  end\nend\n"
    },
    # --- #79 との統合: ジェネリック関数・interface・impl を含むライブラリ・module(以前は範囲外) ---
    "req_library_generic_function" => {
      "main.lm" => "require \"g\"\n#{MAIN_INT}", "g.lm" => "def id[T](x: T): T\n  x\nend\n"
    },
    "mod_with_a_generic_function" => { "main.lm" => "module M\n  def id[T](x: T): T\n    x\n  end\nend\n#{MAIN_INT}" },
    "req_library_impl_block" => {
      "main.lm" => "require \"i\"\n#{MAIN_INT}",
      "i.lm" => "struct S\n  x: Int\nend\ninterface I\n  def f(): Int\nend\nimpl I for S\n  def f(): Int\n    1\n  end\nend\n"
    }
  }.freeze

  # 警告(W001)が読み込んだファイルの名前で出る入力(名前 => [プロジェクト, code])。stderr の警告まで C0 と一致し、.lbc も作る。
  WARNINGS = {
    "w001_warning_in_a_library_module" => [
      { "main.lm" => "require \"a\"\ndef main: Int\n  A::f()\nend\n",
        "a.lm" => "enum T\n  X(Int)\n  Y\nend\nmodule A\n  def f: Int\n    k = 10\n    case X(3)\n    in X(k)\n      k\n    in Y\n      0\n    end + k\n  end\nend\n" },
      "LUMA-W001"
    ]
  }.freeze

  # 入口のパスを `sub/../main.lm`・`dir//main.lm` と綴って指定する入力(名前 => プロジェクト。`doubled_slash` を含む名前が後者)。入口のあるディレクトリが同じなら、同じファイルへの require は循環(T050)で、
  # 読んだファイルの同一性は、綴りに依らず字句の正規化で判断する(ADR 0102)。
  DOT_DOT_ENTRY = {
    "t050_entry_spelled_with_dot_dot" => { "main.lm" => "require \"main\"\n#{MAIN_INT}", "sub/keep" => "x" },
    "t050_entry_spelled_with_doubled_slash" => { "main.lm" => "require \"main\"\n#{MAIN_INT}" },
    "req_entry_spelled_with_dot_dot_reads_the_project_root" => {
      "main.lm" => "require \"u\"\ndef main: Int\n  U::one()\nend\n",
      "u.lm" => "module U\n  def one: Int\n    1\n  end\nend\n", "sub/keep" => "x"
    }
  }.freeze

  # C0 の `exec` した結果と trap を比べる入力(VALID の名前)。
  EXEC = %w[mod_local_call_prefers_the_module_function req_diamond_dependency_is_loaded_once
            req_std_bytes_module mod_method_call_and_try_over_module_results].freeze

  # C0 が診断(code)を出す入力(名前 => [{ ファイル名 => 本文 }, 期待する code])。C1 は同じ位置・文言・終了コード2で、.lbc は作らない。
  # 診断が出るファイルは、入口なら main.lm、ライブラリならその相対パス(`lib/u.lm`)で表示される(ADR 0102)。
  ERRORS = {
    # --- Loader: T048〜T051(ADR 0024 の表) ---
    "t048_parent_directory" => [{ "main.lm" => "require \"../x\"\n#{MAIN_INT}" }, "LUMA-T048"],
    "t048_uppercase_segment" => [{ "main.lm" => "require \"Lib/x\"\n#{MAIN_INT}" }, "LUMA-T048"],
    "t048_extension_given" => [{ "main.lm" => "require \"lib/x.lm\"\n#{MAIN_INT}" }, "LUMA-T048"],
    "t048_absolute_path" => [{ "main.lm" => "require \"/etc/x\"\n#{MAIN_INT}" }, "LUMA-T048"],
    "t048_std_alone" => [{ "main.lm" => "require \"std\"\n#{MAIN_INT}" }, "LUMA-T048"],
    "t048_empty_path" => [{ "main.lm" => "require \"\"\n#{MAIN_INT}" }, "LUMA-T048"],
    "t048_empty_segment" => [{ "main.lm" => "require \"lib//x\"\n#{MAIN_INT}" }, "LUMA-T048"],
    "t048_trailing_slash" => [{ "main.lm" => "require \"lib/\"\n#{MAIN_INT}" }, "LUMA-T048"],
    "t048_digit_first" => [{ "main.lm" => "require \"1abc\"\n#{MAIN_INT}" }, "LUMA-T048"],
    "t048_space_and_quote_are_inspected" => [{ "main.lm" => "require \"a b\\\"c\"\n#{MAIN_INT}" }, "LUMA-T048"],
    "t048_escapes_and_non_ascii_are_inspected" => [{ "main.lm" => "require \"a\\tb\\\\c#x\u00e9\u3042\"\n#{MAIN_INT}" }, "LUMA-T048"],
    "t048_in_a_library_is_reported_in_that_file" => [
      { "main.lm" => "require \"u\"\n#{MAIN_INT}", "u.lm" => "def f: Int\n  1\nend\nrequire \"Bad\"\n" }, "LUMA-T048"
    ],
    "t049_missing_library" => [{ "main.lm" => "require \"lib/missing\"\n#{MAIN_INT}" }, "LUMA-T049"],
    "t049_missing_std_library" => [{ "main.lm" => "require \"std/nothing\"\n#{MAIN_INT}" }, "LUMA-T049"],
    "t049_std_is_not_searched_in_the_project" => [
      { "main.lm" => "require \"std/local\"\n#{MAIN_INT}", "local.lm" => "def f: Int\n  1\nend\n" }, "LUMA-T049"
    ],
    "t049_directory_instead_of_a_file" => [{ "main.lm" => "require \"dir\"\n#{MAIN_INT}", "dir.lm/keep" => "x" }, "LUMA-T049"],
    "t049_missing_in_a_nested_library" => [
      { "main.lm" => "require \"u\"\n#{MAIN_INT}", "u.lm" => "require \"gone\"\n" }, "LUMA-T049"
    ],
    "t050_two_files" => [
      { "main.lm" => "require \"a\"\n#{MAIN_INT}", "a.lm" => "require \"b\"\n", "b.lm" => "\nrequire \"a\"\n" }, "LUMA-T050"
    ],
    "t050_self_require" => [{ "main.lm" => "require \"main\"\n#{MAIN_INT}" }, "LUMA-T050"],
    "t050_library_requires_itself" => [
      { "main.lm" => "require \"a\"\n#{MAIN_INT}", "a.lm" => "def f: Int\n  1\nend\nrequire \"a\"\n" }, "LUMA-T050"
    ],
    "t050_library_requires_the_entry" => [
      { "main.lm" => "require \"a\"\n#{MAIN_INT}", "a.lm" => "require \"main\"\n" }, "LUMA-T050"
    ],
    "t050_three_files_chain_in_the_message" => [
      { "main.lm" => "require \"a\"\n#{MAIN_INT}", "a.lm" => "require \"b\"\n", "b.lm" => "require \"c\"\n",
        "c.lm" => "require \"b\"\n" }, "LUMA-T050"
    ],
    "t051_expression_in_a_library" => [
      { "main.lm" => "require \"a\"\n#{MAIN_INT}", "a.lm" => "1 + 2\n" }, "LUMA-T051"
    ],
    "t051_call_after_definitions_is_a_syntax_error" => [
      { "main.lm" => "require \"a\"\n#{MAIN_INT}", "a.lm" => "def f: Int\n  1\nend\nf()\n" }, "LUMA-P006"
    ],
    # --- 読込んだファイルの字句・構文エラーは、そのファイルの名前で出る ---
    "p005_in_a_library" => [
      { "main.lm" => "require \"a\"\n#{MAIN_INT}", "a.lm" => "def f(: Int\n  1\nend\n" }, "LUMA-P005"
    ],
    "l002_in_a_library" => [
      { "main.lm" => "require \"a\"\n#{MAIN_INT}", "a.lm" => "def f: Int\n  1 @ 2\nend\n" }, "LUMA-L002"
    ],
    "p005_require_path_is_not_a_plain_string" => [{ "main.lm" => "require 1\n#{MAIN_INT}" }, "LUMA-P005"],
    "p_entry_error_comes_before_any_library_is_read" => [
      { "main.lm" => "require \"a\"\ndef main: Int\n  (\nend\n", "a.lm" => "def f(: Int\n  1\nend\n" }, "LUMA-P001"
    ],
    "t049_before_a_later_library_syntax_error" => [
      { "main.lm" => "require \"gone\"\nrequire \"a\"\n#{MAIN_INT}", "a.lm" => "def f(: Int\n" }, "LUMA-T049"
    ],
    "p_first_failing_library_in_expansion_order" => [
      { "main.lm" => "require \"a\"\nrequire \"b\"\n#{MAIN_INT}", "a.lm" => "require \"c\"\n",
        "c.lm" => "def g(: Int\n", "b.lm" => "def h(: Int\n" }, "LUMA-P005"
    ],
    # --- Resolver: T005・T046・T047(ADR 0023・0025) ---
    "t005_module_defined_twice" => [
      { "main.lm" => "module M\n  def f: Int\n    1\n  end\nend\nmodule M\n  def g: Int\n    2\n  end\nend\n#{MAIN_INT}" },
      "LUMA-T005"
    ],
    "t005_module_named_like_a_struct" => [
      { "main.lm" => "struct M\n  x: Int\nend\nmodule M\n  def g: Int\n    2\n  end\nend\n#{MAIN_INT}" }, "LUMA-T005"
    ],
    "t005_module_named_like_an_enum" => [
      { "main.lm" => "enum M\n  A\nend\nmodule M\n  def g: Int\n    2\n  end\nend\n#{MAIN_INT}" }, "LUMA-T005"
    ],
    "t005_module_named_like_a_builtin_type" => [
      { "main.lm" => "module Int\n  def g: Int\n    2\n  end\nend\n#{MAIN_INT}" }, "LUMA-T005"
    ],
    "t005_module_named_like_result" => [
      { "main.lm" => "module Result\n  def g: Int\n    2\n  end\nend\n#{MAIN_INT}" }, "LUMA-T005"
    ],
    "t005_function_defined_twice_in_a_module" => [
      { "main.lm" => "module M\n  def f: Int\n    1\n  end\n\n  def f: Int\n    2\n  end\nend\n#{MAIN_INT}" }, "LUMA-T005"
    ],
    "t005_module_function_named_like_a_constructor" => [
      { "main.lm" => "module M\n  def Some(x: Int): Int\n    x\n  end\nend\n#{MAIN_INT}" }, "LUMA-T005"
    ],
    "t005_module_function_named_like_a_user_constructor" => [
      { "main.lm" => "enum E\n  Red\nend\nmodule M\n  def Red: Int\n    1\n  end\nend\n#{MAIN_INT}" }, "LUMA-T005"
    ],
    "t005_module_collision_is_checked_before_resolution_errors" => [
      { "main.lm" => "def main: Int\n  Nope::f()\nend\nmodule M\n  def f: Int\n    1\n  end\nend\nmodule M\n  def g: Int\n    1\n  end\nend\n" },
      "LUMA-T005"
    ],
    "t005_same_module_in_two_files" => [
      { "main.lm" => "require \"a\"\nrequire \"b\"\n#{MAIN_INT}",
        "a.lm" => "module M\n  def f: Int\n    1\n  end\nend\n", "b.lm" => "module M\n  def g: Int\n    1\n  end\nend\n" },
      "LUMA-T005"
    ],
    "t005_same_function_in_two_files" => [
      { "main.lm" => "require \"a\"\nrequire \"b\"\n#{MAIN_INT}",
        "a.lm" => "def f: Int\n  1\nend\n", "b.lm" => "def f: Int\n  2\nend\n" },
      "LUMA-T005"
    ],
    "t046_undefined_module" => [{ "main.lm" => "def main: Int\n  Nope::f()\nend\n" }, "LUMA-T046"],
    "t046_undefined_nested_module_name" => [{ "main.lm" => "def main: Int\n  Std::Nope.f(1)\nend\n" }, "LUMA-T046"],
    "t046_inside_a_module_function" => [
      { "main.lm" => "module M\n  def f: Int\n    X::g()\n  end\nend\n#{MAIN_INT}" }, "LUMA-T046"
    ],
    "t046_in_a_library_without_the_module_it_needs" => [
      { "main.lm" => "require \"a\"\n#{MAIN_INT}", "a.lm" => "module A\n  def f: Int\n    B::g()\n  end\nend\n" }, "LUMA-T046"
    ],
    "t046_module_not_required" => [{ "main.lm" => "def main: Int\n  Util::twice(2)\nend\n" }, "LUMA-T046"],
    "t046_first_error_in_walk_order" => [
      { "main.lm" => "def main: Int\n  Beta::f() + Alpha::g()\nend\n" }, "LUMA-T046"
    ],
    "t047_module_has_no_such_function" => [
      { "main.lm" => "module M\n  def f: Int\n    1\n  end\nend\ndef main: Int\n  M::g()\nend\n" }, "LUMA-T047"
    ],
    "t047_nested_module_name_has_no_such_function" => [
      { "main.lm" => "module A::B\n  def f: Int\n    1\n  end\nend\ndef main: Int\n  A::B.g()\nend\n" }, "LUMA-T047"
    ],
    "t047_top_level_function_is_not_in_the_module" => [
      { "main.lm" => "module M\n  def f: Int\n    1\n  end\nend\ndef g: Int\n  2\nend\ndef main: Int\n  M::g()\nend\n" }, "LUMA-T047"
    ],
    "t047_in_the_middle_of_an_expression" => [
      { "main.lm" => "module M\n  def f(x: Int): Int\n    x\n  end\nend\ndef main: Int\n  1 + M::f(2) + M::zzz(3)\nend\n" }, "LUMA-T047"
    ],
    "t002_parameter_shadows_the_module_function" => [
      { "main.lm" => "module M\n  def f(x: Int): Int\n    x\n  end\n\n  def g(f: Int): Int\n    f(1)\n  end\nend\n#{MAIN_INT}" },
      "LUMA-T002"
    ],
    "t002_module_function_is_not_visible_unqualified_outside" => [
      { "main.lm" => "module M\n  def f: Int\n    1\n  end\nend\ndef main: Int\n  f()\nend\n" }, "LUMA-T002"
    ],
    # --- 型検査・main の検査は、読み込んだファイルの名前で出る(平らにした後) ---
    "t007_type_error_inside_a_library_module" => [
      { "main.lm" => "require \"a\"\n#{MAIN_INT}", "a.lm" => "module A\n  def f: Int\n    true\n  end\nend\n" }, "LUMA-T007"
    ],
    "t007_type_error_in_an_unused_library_function" => [
      { "main.lm" => "require \"a\"\n#{MAIN_INT}", "a.lm" => "def f: Int\n  \"x\"\nend\n" }, "LUMA-T007"
    ],
    "t001_call_through_the_module_checks_argument_types" => [
      { "main.lm" => "module M\n  def f(x: Int): Int\n    x\n  end\nend\ndef main: Int\n  M::f(true)\nend\n" }, "LUMA-T001"
    ],
    "t012_only_the_module_has_a_main" => [
      { "main.lm" => "module M\n  def main: Int\n    1\n  end\nend\n" }, "LUMA-T012"
    ],
    "t012_no_main_with_a_library" => [
      { "main.lm" => "require \"a\"\n", "a.lm" => "def f: Int\n  1\nend\n" }, "LUMA-T012"
    ],
    "t005_main_in_the_library_and_in_the_entry" => [
      { "main.lm" => "require \"a\"\n#{MAIN_INT}", "a.lm" => "def main: Int\n  2\nend\n" }, "LUMA-T005"
    ]
  }.freeze

  # 範囲外(`interface`・`impl`・ジェネリック関数。#79。`defer`・`do` は #80 で範囲内)。C1 は「未対応」と表示して非0。名前 => [プロジェクト, 表示に含まれる語]。
  # 位置は、そのファイルの名前で出る。
  UNSUPPORTED = {
    # #79 で interface・impl・ジェネリック関数が範囲に入ったので、`std/io` の範囲外は interface ではなく、最初に見つかる Host の組込み関数 `host_write`
    # (std/io.lm:34)になった。`std/file` は先に `std/io` を読むので同じ場所で止まる。
    "std_io_uses_a_host_builtin" => [{ "main.lm" => "require \"std/io\"\n#{MAIN_INT}" }, "組込み関数 host_write", "std/io.lm"],
    "std_file_stops_at_the_first_host_builtin_in_std_io" => [{ "main.lm" => "require \"std/file\"\n#{MAIN_INT}" }, "組込み関数 host_write", "std/io.lm"],
    "module_with_a_host_builtin" => [
      { "main.lm" => "module M\n  def f(h: Int): Int\n    close_resource(h)\n    h\n  end\nend\n#{MAIN_INT}" }, "組込み関数 close_resource", "main.lm"
    ]
  }.freeze

  # `examples/` と `stdlib/` のうち、この範囲で C0 と一致する入口(リポジトリ直下からの相対パス)。`requires/lib/shapes.lm` は入口にするとプロジェクトrootが
  # `lib/` になり `require "lib/util"` が T049、`util.lm`・`linecount.lm` は `main` が無く T012(診断が C0 と一致する)。
  IN_SCOPE_FILES = %w[examples/modules.lm examples/requires/main.lm examples/requires/lib/shapes.lm examples/requires/lib/util.lm
                      examples/lines/linecount.lm stdlib/error.lm stdlib/bytes.lm stdlib/text.lm].freeze

  # rubocop:enable Layout/LineLength
end
