# frozen_string_literal: true

# Issue #76(SH3: String・Bytes・Array・Map のコンパイル)の差分テストで使う入力。C0 の `build`(.lbc のバイト列・診断・終了コード)を
# 基準に C1 と比べる。根拠: docs/spec/self_hosting.md 4節・7節 SH3・8節、ADR 0057・0058・0059・0061・0062・0093〜0095、
# lib/luma/typecheck/{arrays,maps,expressions}.rb(型検査の規則)、lib/luma/compiler/{arrays,maps,text}.rb(命令)。
# 診断のcodeの期待値(ERRORS の第2要素)は、C0 の出力をなぞるだけにしないため、C0 の規則(上のファイル)から手で固定している。
# Lumaのソースは `<<~'LUMA'`(Ruby の補間・エスケープを使わない)で、書いたとおりに置く。
module DiffSh3CollectionInputs # rubocop:disable Metrics/ModuleLength -- 行数の大半は、検査対象のLumaソースの表(データ)
  # 異なる Option[...] を 129 個作る入力(単相化の上限 128 を超える。ADR 0088 決定5、typecheck/generics.rb)。
  # 深さが3以下の別々の型 T を 129 個(Array・Map の入れ子)作り、`def fN(a0: Array[T0], ...)`(13個ずつ)の本体の `a0.pop()` がそれぞれ別の Option[T] を作る。
  # 入れ子を深くせず、関数を分けて幅で数を稼ぐ(深さ129の入れ子や、1つの関数に129個のローカルは、C1 の実行が数十秒〜数分かかった。
  # 型の名前の長さと、代入済みの名前の集合(Flow)の線形探索に比例して遅くなる。Flow の高速化は #75 の範囲)。
  def self.option_limit_source
    pairs = distinct_types.first(129).each_with_index.map { |t, i| ["a#{i}: Array[#{t}]", "  a#{i}.pop()\n"] }
    groups = pairs.each_slice(13)
    defs = groups.each_with_index.map do |group, i|
      "def f#{i}(#{group.map(&:first).join(', ')}): Int\n#{group.map(&:last).join}  0\nend\n"
    end
    "#{defs.join}def main: Int\n  0\nend\n"
  end

  def self.distinct_types
    base = %w[Int Bool Unit String Bytes]
    keys = %w[Int String Bool]
    arrays = base.map { |b| "Array[#{b}]" }
    maps = keys.flat_map { |k| base.map { |b| "Map[#{k}, #{b}]" } }
    level2 = (base + arrays + maps).flat_map { |t| ["Array[#{t}]"] + keys.map { |k| "Map[#{k}, #{t}]" } }
    level3 = level2.map { |t| "Array[#{t}]" }
    (base + level2 + level3).uniq
  end

  # 範囲内で C0 が受理する入力(名前 => ソース)。.lbc がバイト一致し、exec の結果も一致する。
  VALID = {
    # --- String(リテラル・補間。ADR 0012) ---
    "str_literal" => <<~LUMA,
      def main: Int
        s = "hello"
        bytesize(s)
      end
    LUMA
    "str_expression_mode" => <<~LUMA,
      "abc"
    LUMA
    "str_empty" => <<~LUMA,
      def main: Int
        bytesize("") + scalar_count("")
      end
    LUMA
    "str_escapes" => <<~'LUMA',
      def main: Int
        s = "a\nb\tc\rd\"e\\f\#g"
        bytesize(s)
      end
    LUMA
    "str_unicode_sizes" => <<~LUMA,
      def main: Int
        s = "こんにちは 🎉 é"
        bytesize(s) * 1000 + scalar_count(s)
      end
    LUMA
    "str_json_special_chars" => "def main: Int\n  s = \"\u2028\u0085\u007f\u00a0\u{10FFFF}\"\n  bytesize(s)\nend\n",
    "str_constants_shared" => <<~LUMA,
      def main: Int
        a = "x"
        b = "x"
        c = 1
        d = "1"
        e = ""
        bytesize(a) + bytesize(b) + c + bytesize(d) + bytesize(e)
      end
    LUMA
    "str_params_and_returns" => <<~'LUMA',
      def greet(name: String, n: Int): String
        "hi #{name} x#{n}"
      end
      def main: Int
        bytesize(greet("世界", 3))
      end
    LUMA
    "str_reassign" => <<~'LUMA',
      def main: Int
        s = "a"
        s = "b#{s}"
        s = "#{s}#{s}"
        bytesize(s)
      end
    LUMA
    "interp_each_displayable_type" => <<~'LUMA',
      def main: Int
        s = "#{1}-#{true}-#{()}-#{"x"}-#{1 + 2}-#{1 < 2}"
        bytesize(s)
      end
    LUMA
    "interp_nested" => <<~'LUMA',
      def main: Int
        n = 5
        s = "a#{"b#{n}c"}d"
        bytesize(s)
      end
    LUMA
    "interp_with_calls" => <<~'LUMA',
      def twice(n: Int): Int
        n * 2
      end
      def label(b: Bool): String
        "<#{b}>"
      end
      def main: Int
        s = "v=#{twice(4)} #{label(twice(1) > 1)}"
        bytesize(s)
      end
    LUMA
    "interp_only_one_expression" => <<~'LUMA',
      def main: Int
        s = "#{41 + 1}"
        bytesize(s)
      end
    LUMA
    "interp_array_len_and_index" => <<~'LUMA',
      def main: Int
        xs = [4, 5, 6]
        s = "#{xs.len()}:#{xs[1]}"
        bytesize(s)
      end
    LUMA
    # --- Bytes と組込み(ADR 0012・0025・0057・0062) ---
    "bytes_to_bytes_and_length" => <<~LUMA,
      def main: Int
        b = to_bytes("aあ")
        byte_length(b)
      end
    LUMA
    "bytes_get_slice_concat" => <<~LUMA,
      def main: Int
        b = to_bytes("abcdef")
        c = bytes_slice(b, 1, 3)
        d = bytes_concat(b, c)
        bytes_get(d, 0) + byte_length(d) * 1000 + bytes_get(c, 2)
      end
    LUMA
    "bytes_from_array_and_byte_array" => <<~LUMA,
      def main: Int
        b = bytes_from_array([104, 105, 0, 255])
        xs = byte_array(b)
        xs.len() * 1000 + xs[3]
      end
    LUMA
    "bytes_params_and_returns" => <<~LUMA,
      def join(a: Bytes, b: Bytes): Bytes
        bytes_concat(a, b)
      end
      def main: Int
        byte_length(join(to_bytes("ab"), to_bytes("cde")))
      end
    LUMA
    "bytes_string_from_utf8_discarded_and_kept" => <<~LUMA,
      def main: Int
        string_from_utf8(to_bytes("a"))
        r = string_from_utf8(bytes_from_array([227, 129, 130]))
        r = string_from_utf8(bytes_from_array([255]))
        1
      end
    LUMA
    "bytes_string_from_utf8_arg_instantiates_first" => <<~LUMA,
      def main: Int
        xs = [7]
        r = string_from_utf8(if true
          xs.pop()
          to_bytes("a")
        else
          to_bytes("b")
        end)
        1
      end
    LUMA
    # --- Array(ADR 0016・0017・0059) ---
    "arr_literal_and_index" => <<~LUMA,
      def main: Int
        xs = [10, 20, 30]
        xs[1] + xs[2]
      end
    LUMA
    "arr_push_set_len" => <<~LUMA,
      def main: Int
        xs = [1, 2]
        xs.push(3)
        xs.set(0, 100)
        xs.len() * 1000 + xs[0] + xs[2]
      end
    LUMA
    "arr_pop_statement_and_bound" => <<~LUMA,
      def main: Int
        xs = [1, 2]
        xs.pop()
        r = xs.pop()
        r = xs.pop()
        xs.len()
      end
    LUMA
    "arr_pop_loop_empties" => <<~LUMA,
      def main: Int
        xs = [1, 2, 3, 4]
        n = 0
        while xs.len() > 0
          xs.pop()
          n = n + 1
        end
        n
      end
    LUMA
    "arr_empty_typed_declarations" => <<~LUMA,
      def main: Int
        a: Array[Int] = []
        b: Array[String] = []
        c: Array[Array[Int]] = []
        d: Array[Bool] = []
        a.push(1)
        b.push("x")
        c.push(a)
        d.push(true)
        a.len() + b.len() + c.len() + d.len() + c[0][0]
      end
    LUMA
    "arr_nested_literal_and_index" => <<~LUMA,
      def main: Int
        m = [[1, 2], [3]]
        m[0][1] + m[1][0] + m.len()
      end
    LUMA
    "arr_element_types" => <<~LUMA,
      def main: Int
        a = ["a", "bb"]
        b = [true, false]
        c = [(), ()]
        d = [[true], [false, true]]
        e = [to_bytes("x")]
        a.len() + b.len() + c.len() + d.len() + e.len()
      end
    LUMA
    "arr_shared_by_reference" => <<~LUMA,
      def fill(xs: Array[Int], n: Int): Unit
        i = 0
        while i < n
          xs.push(i * i)
          i = i + 1
        end
      end
      def squares(n: Int): Array[Int]
        xs: Array[Int] = []
        fill(xs, n)
        xs
      end
      def main: Int
        ys = squares(5)
        ys.set(0, 100)
        ys[0] + ys[4] + ys.len()
      end
    LUMA
    "arr_type_table_in_emission_order" => <<~LUMA,
      def only_param(xs: Array[String]): Int
        xs.len()
      end
      def first: Int
        a = [[1]]
        b = ["s"]
        a.len() + b.len()
      end
      def second: Int
        c = [true]
        d = [2]
        e = [[3]]
        c.len() + d.len() + e.len()
      end
      def main: Int
        only_param(["z"]) + first() + second()
      end
    LUMA
    "arr_index_evaluation_order" => <<~LUMA,
      def next(xs: Array[Int]): Int
        xs.push(xs.len())
        xs.len()
      end
      def main: Int
        xs = [0]
        xs[next(xs) - 1] * 100 + xs[next(xs) - 1] * 10 + next(xs)
      end
    LUMA
    "arr_set_argument_order" => <<~LUMA,
      def bump(xs: Array[Int]): Int
        xs.push(9)
        xs.len() - 1
      end
      def main: Int
        xs = [1, 2]
        xs.set(bump(xs), bump(xs) + 100)
        xs[2] + xs[3] * 10
      end
    LUMA
    "arr_pop_option_types_in_function_order" => <<~LUMA,
      def a: Int
        xs = [1]
        xs.pop()
        0
      end
      def b: Int
        xs = ["s"]
        xs.pop()
        ys = [[1]]
        ys.pop()
        0
      end
      def c: Int
        xs = [2]
        xs.pop()
        0
      end
      def main: Int
        a() + b() + c()
      end
    LUMA
    "arr_branch_types_and_while" => <<~LUMA,
      def pick(flag: Bool): Array[Int]
        if flag
          [1, 2]
        else
          [3]
        end
      end
      def main: Int
        xs = pick(true)
        ys = pick(false)
        xs = ys
        total = 0
        i = 0
        while i < xs.len()
          total = total + xs[i]
          i = i + 1
        end
        total
      end
    LUMA
    "arr_string_set_and_push" => <<~LUMA,
      def main: Int
        xs = ["a"]
        xs.push("bb")
        xs.set(0, "ccc")
        bytesize(xs[0]) * 10 + bytesize(xs[1])
      end
    LUMA
    "arr_large_ints" => <<~LUMA,
      def main: Int
        xs = [123456789012345678901234567890, 0 - 5]
        xs[0] % 1000 + xs[1]
      end
    LUMA
    "trap_array_index_out_of_range" => <<~LUMA,
      def main: Int
        xs = [1, 2, 3]
        xs[3]
      end
    LUMA
    "trap_array_index_negative" => <<~LUMA,
      def main: Int
        xs = [1, 2, 3]
        xs[0 - 1]
      end
    LUMA
    "trap_array_set_out_of_range" => <<~LUMA,
      def main: Int
        xs = [1]
        xs.set(1, 5)
        0
      end
    LUMA
    "trap_bytes_get_out_of_range" => <<~LUMA,
      def main: Int
        bytes_get(to_bytes("ab"), 2)
      end
    LUMA
    "trap_bytes_slice_range" => <<~LUMA,
      def main: Int
        byte_length(bytes_slice(to_bytes("ab"), 1, 5))
      end
    LUMA
    "trap_bytes_from_array_value" => <<~LUMA,
      def main: Int
        byte_length(bytes_from_array([1, 256]))
      end
    LUMA
    # --- Map(ADR 0058 決定2・0061) ---
    "map_string_int_all_methods" => <<~LUMA,
      def main: Int
        m = Map[String, Int]()
        m.set("a", 1)
        m.set("bb", 2)
        m.set("a", 3)
        m.has("a")
        m.get("a")
        m.remove("bb")
        ks = m.keys()
        m.len() * 100 + ks.len()
      end
    LUMA
    "map_insertion_order_keys" => <<~LUMA,
      def main: Int
        m = Map[String, Int]()
        m.set("bb", 1)
        m.set("a", 2)
        m.set("ccc", 3)
        ks = m.keys()
        bytesize(ks[0]) * 100 + bytesize(ks[1]) * 10 + bytesize(ks[2])
      end
    LUMA
    "map_key_types_and_value_types" => <<~LUMA,
      def main: Int
        a = Map[Int, String]()
        b = Map[Bool, Int]()
        c = Map[String, Array[Int]]()
        d = Map[Int, Map[String, Bool]]()
        a.set(1, "x")
        b.set(true, 1)
        c.set("k", [1, 2])
        d.set(0, Map[String, Bool]())
        a.get(1)
        c.get("k")
        d.get(0)
        a.len() + b.len() + c.len() + d.len()
      end
    LUMA
    "map_annotated_params_and_returns" => <<~LUMA,
      def make: Map[String, Int]
        m: Map[String, Int] = Map[String, Int]()
        m.set("one", 1)
        m
      end
      def total(m: Map[String, Int]): Int
        m.len()
      end
      def main: Int
        total(make())
      end
    LUMA
    "map_type_table_in_emission_order" => <<~LUMA,
      def main: Int
        a = Map[Int, Int]()
        b = Map[String, Int]()
        c = Map[Int, Int]()
        a.len() + b.len() + c.len()
      end
    LUMA
    "map_get_arg_instantiates_after_result" => <<~LUMA,
      def main: Int
        ms = Map[Int, String]()
        ys = [true]
        ms.get(if true
          ys.pop()
          1
        else
          2
        end)
        0
      end
    LUMA
    "map_in_interpolation_and_loop" => <<~'LUMA',
      def main: Int
        m = Map[Int, Int]()
        i = 0
        while i < 5
          m.set(i, i * i)
          i = i + 1
        end
        s = "#{m.len()}"
        bytesize(s) + m.len()
      end
    LUMA
    "map_has_and_remove_in_conditions" => <<~LUMA,
      def main: Int
        m = Map[String, Int]()
        m.set("a", 1)
        n = 0
        if m.has("a")
          n = n + 1
        end
        if m.remove("a") && m.has("a") == false
          n = n + 10
        end
        n
      end
    LUMA
    "map_remove_missing_and_get_missing" => <<~LUMA,
      def main: Int
        m = Map[String, Int]()
        m.remove("none")
        m.get("none")
        m.has("none")
        m.len()
      end
    LUMA
    # --- 組合せ(範囲全体を通る小さなプログラム) ---
    "combo_word_lengths" => <<~'LUMA',
      def count_bytes(words: Array[String]): Map[String, Int]
        m = Map[String, Int]()
        i = 0
        while i < words.len()
          m.set(words[i], bytesize(words[i]))
          i = i + 1
        end
        m
      end
      def main: Int
        words = ["みどり", "red", "blue"]
        m = count_bytes(words)
        ks = m.keys()
        label = "#{ks[0]}/#{ks.len()}"
        bytesize(label) + m.len()
      end
    LUMA
    "main_unit_with_string_local" => <<~LUMA
      def main: Unit
        s = "x"
        ()
      end
    LUMA
  }.freeze

  # exec の結果(stdout・終了コード)も比べる入力。trap を含む。
  EXEC = %w[
    str_unicode_sizes str_escapes interp_each_displayable_type interp_with_calls
    interp_array_len_and_index bytes_get_slice_concat bytes_from_array_and_byte_array
    arr_push_set_len arr_pop_statement_and_bound arr_empty_typed_declarations
    arr_shared_by_reference arr_index_evaluation_order arr_set_argument_order
    arr_branch_types_and_while arr_string_set_and_push arr_large_ints map_string_int_all_methods
    map_insertion_order_keys map_key_types_and_value_types map_has_and_remove_in_conditions
    map_in_interpolation_and_loop combo_word_lengths trap_array_index_out_of_range
    trap_array_index_negative trap_array_set_out_of_range trap_bytes_get_out_of_range
    trap_bytes_slice_range trap_bytes_from_array_value
  ].freeze

  # trap で終わる EXEC の入力(終了コード1)。
  TRAPS = %w[trap_array_index_out_of_range trap_array_index_negative trap_array_set_out_of_range
             trap_bytes_get_out_of_range trap_bytes_slice_range trap_bytes_from_array_value].freeze

  # C0 が診断で拒否する入力(名前 => [ソース, 診断の code])。stderr・終了コード2・.lbc なしが C0 と一致する。
  ERRORS = {
    "t001_index_on_int" => [<<~LUMA, "LUMA-T001"],
      def main: Int
        x = 1
        x[0]
      end
    LUMA
    "t001_index_on_string" => [<<~LUMA, "LUMA-T001"],
      def main: Int
        s = "abc"
        s[0]
      end
    LUMA
    "t001_index_on_map" => [<<~LUMA, "LUMA-T001"],
      def main: Int
        m = Map[Int, Int]()
        m[0]
      end
    LUMA
    "t001_index_not_int" => [<<~LUMA, "LUMA-T001"],
      def main: Int
        xs = [1]
        xs[true]
      end
    LUMA
    "t001_array_elements_differ" => [<<~LUMA, "LUMA-T001"],
      def main: Int
        xs = [1, true]
        0
      end
    LUMA
    "t001_array_element_has_no_value" => [<<~LUMA, "LUMA-T001"],
      def main: Int
        xs = [if true
          return 1
        else
          return 2
        end]
        0
      end
    LUMA
    "t001_push_wrong_type" => [<<~LUMA, "LUMA-T001"],
      def main: Int
        xs = [1]
        xs.push("a")
        0
      end
    LUMA
    "t001_set_index_not_int" => [<<~LUMA, "LUMA-T001"],
      def main: Int
        xs = [1]
        xs.set("a", 1)
        0
      end
    LUMA
    "t001_method_on_int" => [<<~LUMA, "LUMA-T001"],
      def main: Int
        x = 1
        x.foo()
        1
      end
    LUMA
    "t001_method_on_string" => [<<~LUMA, "LUMA-T001"],
      def main: Int
        s = "abc"
        s.len()
      end
    LUMA
    "t001_interpolate_array" => [<<~'LUMA', "LUMA-T001"],
      def main: Int
        s = "a#{[1]}"
        0
      end
    LUMA
    "t001_interpolate_bytes" => [<<~'LUMA', "LUMA-T001"],
      def main: Int
        s = "a#{to_bytes("x")}"
        0
      end
    LUMA
    "t001_string_plus_string" => [<<~LUMA, "LUMA-T001"],
      def main: Int
        s = "a" + "b"
        0
      end
    LUMA
    "t001_string_equality" => [<<~LUMA, "LUMA-T001"],
      def main: Int
        if "a" == "b"
          1
        else
          2
        end
      end
    LUMA
    "t001_builtin_argument_type" => [<<~LUMA, "LUMA-T001"],
      def main: Int
        bytesize(1)
      end
    LUMA
    "t001_bytes_from_array_of_strings" => [<<~LUMA, "LUMA-T001"],
      def main: Int
        byte_length(bytes_from_array(["a"]))
      end
    LUMA
    "t001_declare_array_element_type" => [<<~LUMA, "LUMA-T001"],
      def main: Int
        xs: Array[Int] = ["a"]
        0
      end
    LUMA
    "t001_empty_array_for_int_declaration" => [<<~LUMA, "LUMA-T001"],
      def main: Int
        x: Int = []
        0
      end
    LUMA
    "t001_map_set_value_type" => [<<~LUMA, "LUMA-T001"],
      def main: Int
        m = Map[String, Int]()
        m.set("a", "b")
        0
      end
    LUMA
    "t001_map_get_key_type" => [<<~LUMA, "LUMA-T001"],
      def main: Int
        m = Map[String, Int]()
        m.get(1)
        0
      end
    LUMA
    "t001_pop_result_is_not_int" => [<<~LUMA, "LUMA-T001"],
      def main: Int
        xs = [1]
        n: Int = xs.pop()
        n
      end
    LUMA
    "t001_interpolate_option" => [<<~'LUMA', "LUMA-T001"],
      def main: Int
        xs = [1]
        s = "#{xs.pop()}"
        0
      end
    LUMA
    "t001_equality_on_option" => [<<~LUMA, "LUMA-T001"],
      def main: Int
        xs = [1]
        if xs.pop() == xs.pop()
          1
        else
          2
        end
      end
    LUMA
    "t006_if_condition_string" => [<<~LUMA, "LUMA-T006"],
      def main: Int
        if "a"
          1
        else
          2
        end
      end
    LUMA
    "t002_undefined_array_method" => [<<~LUMA, "LUMA-T002"],
      def main: Int
        xs = [1]
        xs.foo()
        0
      end
    LUMA
    "t002_undefined_map_method" => [<<~LUMA, "LUMA-T002"],
      def main: Int
        m = Map[Int, Int]()
        m.push(1)
        0
      end
    LUMA
    "t002_undefined_type_in_array" => [<<~LUMA, "LUMA-T002"],
      def main: Int
        xs: Array[Foo] = []
        0
      end
    LUMA
    "t002_lowercase_type_name" => [<<~LUMA, "LUMA-T002"],
      def main: Int
        s: string = "a"
        0
      end
    LUMA
    "t002_signature_before_body_error" => [<<~LUMA, "LUMA-T002"],
      def main: Int
        undefined_name
      end
      def f(xs: Array[Foo]): Int
        1
      end
    LUMA
    "t009_push_without_argument" => [<<~LUMA, "LUMA-T009"],
      def main: Int
        xs = [1]
        xs.push()
        0
      end
    LUMA
    "t009_len_with_argument" => [<<~LUMA, "LUMA-T009"],
      def main: Int
        xs = [1]
        xs.len(1)
      end
    LUMA
    "t009_map_set_one_argument" => [<<~LUMA, "LUMA-T009"],
      def main: Int
        m = Map[Int, Int]()
        m.set(1)
        0
      end
    LUMA
    "t009_builtin_argument_count" => [<<~LUMA, "LUMA-T009"],
      def main: Int
        byte_length(bytes_slice(to_bytes("ab"), 1))
      end
    LUMA
    "t009_map_new_with_argument" => [<<~LUMA, "LUMA-T009"],
      def main: Int
        m = Map[Int, Int](1)
        0
      end
    LUMA
    "t024_array_without_type_argument" => [<<~LUMA, "LUMA-T024"],
      def main: Int
        xs: Array = []
        0
      end
    LUMA
    "t024_array_two_type_arguments" => [<<~LUMA, "LUMA-T024"],
      def main: Int
        xs: Array[Int, Int] = []
        0
      end
    LUMA
    "t024_string_with_type_argument" => [<<~LUMA, "LUMA-T024"],
      def main: Int
        s: String[Int] = "a"
        0
      end
    LUMA
    "t024_map_type_with_one_argument" => [<<~LUMA, "LUMA-T024"],
      def main: Int
        m: Map[Int] = Map[Int, Int]()
        0
      end
    LUMA
    "t024_map_new_with_one_type_argument" => [<<~LUMA, "LUMA-T024"],
      def main: Int
        m = Map[Int]()
        0
      end
    LUMA
    "t025_empty_array_without_declaration" => [<<~LUMA, "LUMA-T025"],
      def main: Int
        xs = []
        0
      end
    LUMA
    "t025_empty_array_as_argument" => [<<~LUMA, "LUMA-T025"],
      def f(xs: Array[Int]): Int
        xs.len()
      end
      def main: Int
        f([])
      end
    LUMA
    "t069_map_key_array" => [<<~LUMA, "LUMA-T069"],
      def main: Int
        m = Map[Array[Int], Int]()
        0
      end
    LUMA
    "t069_map_key_unit_in_annotation" => [<<~LUMA, "LUMA-T069"],
      def main: Int
        m: Map[Unit, Int] = Map[Int, Int]()
        0
      end
    LUMA
    "t069_map_key_bytes" => [<<~LUMA, "LUMA-T069"],
      def f(m: Map[Bytes, Int]): Int
        0
      end
      def main: Int
        0
      end
    LUMA
    "t004_array_reassign_other_type" => [<<~LUMA, "LUMA-T004"],
      def main: Int
        xs = [1]
        xs = ["a"]
        0
      end
    LUMA
    "t004_string_reassign_int" => [<<~LUMA, "LUMA-T004"],
      def main: Int
        s = "a"
        s = 1
        0
      end
    LUMA
    "t007_array_return_mismatch" => [<<~LUMA, "LUMA-T007"],
      def f: Array[Int]
        ["a"]
      end
      def main: Int
        0
      end
    LUMA
    "t008_if_branches_array_types_differ" => [<<~LUMA, "LUMA-T008"],
      def main: Int
        xs = if true
          [1]
        else
          ["a"]
        end
        0
      end
    LUMA
    "t012_main_returns_string" => [<<~LUMA, "LUMA-T012"],
      def main: String
        "x"
      end
    LUMA
    "t012_main_returns_array" => [<<~LUMA, "LUMA-T012"],
      def main: Array[Int]
        [1]
      end
    LUMA
    "t044_each_without_block" => [<<~LUMA, "LUMA-T044"],
      def main: Int
        xs = [1]
        xs.each()
        0
      end
    LUMA
    "t046_in_interpolation" => [<<~'LUMA', "LUMA-T046"],
      def main: Int
        s = "a#{Foo::f(1)}"
        0
      end
    LUMA
    "t046_in_array_literal" => [<<~LUMA, "LUMA-T046"],
      def main: Int
        xs = [1, Foo::f(1)]
        0
      end
    LUMA
    "t046_in_method_receiver" => [<<~LUMA, "LUMA-T046"],
      def main: Int
        Foo::f(1).len()
      end
    LUMA
    "t046_in_method_argument" => [<<~LUMA, "LUMA-T046"],
      def main: Int
        xs = [1]
        xs.push(Foo::f(1))
        0
      end
    LUMA
    "t046_in_index" => [<<~LUMA, "LUMA-T046"],
      def main: Int
        xs = [1]
        xs[Foo::f(1)]
      end
    LUMA
    "t005_function_named_map" => [<<~LUMA, "LUMA-T005"],
      def Map: Int
        1
      end
      def main: Int
        0
      end
    LUMA
    "t005_function_named_bytes_slice" => [<<~LUMA, "LUMA-T005"],
      def bytes_slice(n: Int): Int
        n
      end
      def main: Int
        0
      end
    LUMA
    "t003_array_read_before_assignment" => [<<~LUMA, "LUMA-T003"],
      def main: Int
        if true
          xs = [1]
        end
        xs.len()
      end
    LUMA
    "l_unterminated_string" => [<<~LUMA, "LUMA-L003"],
      def main: Int
        s = "abc
        0
      end
    LUMA
    "l_invalid_escape" => [<<~'LUMA', "LUMA-L004"],
      def main: Int
        s = "a\qb"
        0
      end
    LUMA
    "t022_option_instance_limit" => [option_limit_source, "LUMA-T022"]
  }.freeze

  # C1 が「未対応」と明示して非0で終わる入力(名前 => [ソース, 表示に含まれる最初の範囲外の名前])。
  UNSUPPORTED = {
    "option_annotation" => [<<~LUMA, "Option"],
      def f(x: Option[Int]): Int
        1
      end
      def main: Int
        1
      end
    LUMA
    "option_inside_array_type" => [<<~LUMA, "Option"],
      def main: Int
        xs: Array[Option[Int]] = []
        1
      end
    LUMA
    "result_inside_map_type" => [<<~LUMA, "Result"],
      def main: Int
        m = Map[String, Result[Int, Error]]()
        1
      end
    LUMA
    "host_builtin_args" => [<<~LUMA, "組込み関数 host_args"],
      def main: Int
        host_args().len()
      end
    LUMA
    "host_builtin_open_resource" => [<<~LUMA, "組込み関数 open_resource"],
      def main: Int
        open_resource("x")
      end
    LUMA
    "method_with_do_block" => [<<~LUMA, "do ブロック"],
      def main: Int
        xs = [1]
        xs.each do |x|
          ()
        end
        0
      end
    LUMA
    "map_with_do_block" => [<<~LUMA, "do ブロック"],
      def main: Int
        m = Map[Int, Int]() do
          ()
        end
        0
      end
    LUMA
    "generic_call_on_collection" => [<<~LUMA, "型適用"],
      def f(x: Int): Int
        x
      end
      def main: Int
        f[Int](1)
      end
    LUMA
    "option_pattern_on_pop" => [<<~LUMA, "case"],
      def main: Int
        xs = [1]
        case xs.pop()
        in Some(v)
          v
        in None
          0
        end
      end
    LUMA
    "field_get_on_array" => [<<~LUMA, "フィールド参照"],
      def main: Int
        xs = [1]
        xs.size
      end
    LUMA
    "first_unsupported_wins_over_later" => [<<~LUMA, "コンストラクタ Some"],
      def main: Int
        a = Some(1)
        b = Ok(2)
        1
      end
    LUMA
    "unsupported_in_interpolation_part" => [<<~'LUMA', "コンストラクタ None"],
      def main: Int
        s = "a#{None}b#{Some(1)}"
        1
      end
    LUMA
    "struct_after_supported_code" => [<<~LUMA, "struct"]
      def main: Int
        xs = [1, 2]
        1
      end
      struct P
        x: Int
      end
    LUMA
  }.freeze

  # 範囲内の例(examples/ と bench/ のうち、この単位の範囲で書かれたもの)。
  IN_SCOPE_FILES = %w[examples/strings.lm examples/arrays.lm examples/mir_array.lm examples/mir_string.lm].freeze
end
