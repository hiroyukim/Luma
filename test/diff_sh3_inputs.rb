# frozen_string_literal: true

# Issue #75(SH3 の最初の縦スライス: Int/Bool/Unit の `build`)の差分テストで使う入力。C0 の `build`(.lbc のバイト列・診断・終了コード)を
# 基準に C1 と比べる。根拠: docs/spec/self_hosting.md 4節・7節 SH3・8節、ADR 0088・0091・0092。
# 診断のcodeの期待値(ERRORS の第2要素)は、C0 の出力をなぞるだけにしないため、手で固定する。
# Lumaのソースは、書いたとおりに読めるよう、ヒアドキュメント(`<<~LUMA`。補間を含むソースだけ `<<~'LUMA'`)で置く。
module DiffSh3Inputs # rubocop:disable Metrics/ModuleLength -- 行数の大半は、検査対象のLumaソースの表(データ)
  # 範囲内で C0 が受理する入力(名前 => ソース)。.lbc がバイト一致し、exec の結果も一致する。
  VALID = {
    "expr_arith" => <<~LUMA,
      1 + 2 * 3
    LUMA
    "expr_compare" => <<~LUMA,
      1 + 2 * 3 < 8
    LUMA
    "expr_unary" => <<~LUMA,
      -(2 + 3) * +4 - -1
    LUMA
    "expr_logic" => <<~LUMA,
      true && false || true
    LUMA
    "expr_division_rounds_toward_zero" => <<~LUMA,
      (0 - 7) / 2 + (0 - 7) % 2
    LUMA
    "expr_unit" => <<~LUMA,
      ()
    LUMA
    "expr_huge_int" => <<~LUMA,
      123456789012345678901234567890 * 98765432109876543210
    LUMA
    "expr_with_local_in_if" => <<~LUMA,
      if 1 < 2
        x = 5
        y = x * 2
        y + x
      else
        0
      end
    LUMA
    "expr_comment_and_crlf" => "# コメント\r\n1 + 2 # 末尾\r\n",
    "expr_parens_span" => <<~LUMA,
      ((1 + 2)) * (3)
    LUMA
    "fib" => <<~LUMA,
      def fib(n: Int): Int
        if n < 2
          n
        else
          fib(n - 1) + fib(n - 2)
        end
      end

      def main: Int
        fib(15)
      end
    LUMA
    "fact_bigint" => <<~LUMA,
      def fact(n: Int): Int
        if n <= 1
          1
        else
          n * fact(n - 1)
        end
      end
      def main: Int
        fact(25)
      end
    LUMA
    "gcd_while" => <<~LUMA,
      def gcd(a: Int, b: Int): Int
        while b != 0
          t = b
          b = a % b
          a = t
        end
        a
      end
      def main: Int
        gcd(48, 18)
      end
    LUMA
    "early_return" => <<~LUMA,
      def f(limit: Int): Int
        i = 0
        while true
          i = i + 1
          if i * i > limit
            return i
          end
        end
        0
      end
      def main: Int
        f(50)
      end
    LUMA
    "mutual_recursion" => <<~LUMA,
      def even(n: Int): Bool
        if n == 0
          true
        else
          odd(n - 1)
        end
      end
      def odd(n: Int): Bool
        if n == 0
          false
        else
          even(n - 1)
        end
      end
      def main: Int
        if even(10)
          1
        else
          0
        end
      end
    LUMA
    "short_circuit_and" => <<~LUMA,
      def main: Int
        if false && (1 / 0 == 0)
          1
        else
          2
        end
      end
    LUMA
    "short_circuit_or" => <<~LUMA,
      def main: Int
        if true || (1 / 0 == 0)
          1
        else
          2
        end
      end
    LUMA
    "if_as_value" => <<~LUMA,
      def main: Int
        x = if 1 < 2
          10
        else
          20
        end
        x + 1
      end
    LUMA
    "bool_var_and_unit_call" => <<~LUMA,
      def noop: Unit
        ()
      end
      def main: Int
        ok = 3 > 2
        noop()
        if ok
          9
        else
          0
        end
      end
    LUMA
    "main_unit" => <<~LUMA,
      def main: Unit
        x = 1
        x = x + 1
      end
    LUMA
    "declare_typed" => <<~LUMA,
      def main: Int
        a: Int = 3
        b: Bool = a > 2
        c: Unit = ()
        if b
          a
        else
          0
        end
      end
    LUMA
    "elsif_chain" => <<~LUMA,
      def sign(n: Int): Int
        if n < 0
          0 - 1
        elsif n == 0
          0
        else
          1
        end
      end
      def main: Int
        sign(0 - 5) + sign(0) + sign(7)
      end
    LUMA
    "if_without_else" => <<~LUMA,
      def main: Int
        x = 1
        if x == 1
          x = 2
        end
        x
      end
    LUMA
    "empty_unit_body" => <<~LUMA,
      def nothing: Unit
      end
      def main: Unit
        nothing()
      end
    LUMA
    "return_without_value" => <<~LUMA,
      def f(n: Int): Unit
        if n > 0
          return
        end
        ()
      end
      def main: Unit
        f(1)
      end
    LUMA
    "return_only_body" => <<~LUMA,
      def f: Int
        return 1
      end
      def main: Int
        f()
      end
    LUMA
    "nested_while" => <<~LUMA,
      def main: Int
        i = 0
        s = 0
        while i < 4
          j = 0
          while j < 3
            s = s + i * j
            j = j + 1
          end
          i = i + 1
        end
        s
      end
    LUMA
    "equality_bool" => <<~LUMA,
      def main: Int
        if (1 < 2) == (3 < 4)
          1
        else
          0
        end
      end
    LUMA
    "constants_shared_and_distinct" => <<~LUMA,
      def main: Int
        a = 1
        b = true
        c = 1
        d = false
        e = true
        if b && e || d
          a + c
        else
          0
        end
      end
    LUMA
    "variable_named_like_function" => <<~LUMA,
      def g(x: Int): Int
        x + 1
      end
      def main: Int
        g = 2
        g(g)
      end
    LUMA
    "function_defined_after_use" => <<~LUMA,
      def main: Int
        later(2)
      end
      def later(x: Int): Int
        x * 3
      end
    LUMA
    "semicolons" => <<~LUMA,
      def main: Int; x = 1; y = 2; x + y; end
    LUMA
    "multibyte_comment" => <<~LUMA,
      # 日本語のコメント
      def main: Int
        # ここも
        42
      end
    LUMA
    # return の後ろ(到達不能)では、どの変数も代入済みとして読める。return で終わる分岐は、合流で無視される(C0 の Flow の nil)
    "dead_code_read_after_return" => <<~LUMA,
      def f(n: Int): Int
        x = n
        return x
        x
      end
      def main: Int
        f(3)
      end
    LUMA
    "return_in_branch_then_read" => <<~LUMA,
      def f(c: Bool): Int
        if c
          return 1
        else
          y = 2
        end
        y
      end
      def main: Int
        f(false)
      end
    LUMA
    # ローカル slot は、値の式の中で新しく使われた slot の後に、代入先へ割り当てる
    "slot_order_nested_store" => <<~LUMA,
      def main: Int
        x = if true
          y = 5
          y + 1
        else
          0
        end
        x
      end
    LUMA
    "trap_div_zero" => <<~LUMA,
      def main: Int
        1 / 0
      end
    LUMA
    "trap_rem_zero" => <<~LUMA,
      def main: Int
        1 % 0
      end
    LUMA
    "trap_recursion_limit" => <<~LUMA
      def f(n: Int): Int
        f(n + 1)
      end
      def main: Int
        f(0)
      end
    LUMA
  }.freeze

  # exec の結果(stdout・終了コード)も比べる入力。trap を含む。
  EXEC = %w[fib fact_bigint gcd_while early_return short_circuit_and if_as_value trap_div_zero trap_rem_zero
            trap_recursion_limit expr_division_rounds_toward_zero].freeze

  # C0 が型検査などで拒否する入力(名前 => [ソース, 期待する診断の code])。診断(code・位置・文言)と終了コード2が C0 と一致し、
  # .lbc は作られない。
  ERRORS = {
    "t001_bool_plus_int" => [<<~LUMA, "LUMA-T001"],
      def main: Int
        true + 1
      end
    LUMA
    "t001_unary_on_bool" => [<<~LUMA, "LUMA-T001"],
      def main: Int
        -true
      end
    LUMA
    "t001_unit_equality" => [<<~LUMA, "LUMA-T001"],
      def main: Int
        if () == ()
          1
        else
          0
        end
      end
    LUMA
    "t001_equality_types_differ" => [<<~LUMA, "LUMA-T001"],
      def main: Int
        if 1 == true
          1
        else
          0
        end
      end
    LUMA
    "t001_logical_on_int" => [<<~LUMA, "LUMA-T001"],
      def main: Int
        if 1 && true
          1
        else
          0
        end
      end
    LUMA
    "t001_argument_type" => [<<~LUMA, "LUMA-T001"],
      def f(x: Int): Int
        x
      end
      def main: Int
        f(true)
      end
    LUMA
    "t001_declare_initial_value" => [<<~LUMA, "LUMA-T001"],
      def main: Int
        x: Int = true
        x
      end
    LUMA
    "t002_undefined_variable" => [<<~LUMA, "LUMA-T002"],
      def main: Int
        y
      end
    LUMA
    "t002_undefined_function" => [<<~LUMA, "LUMA-T002"],
      def main: Int
        nothing(1)
      end
    LUMA
    "t002_undefined_type" => [<<~LUMA, "LUMA-T002"],
      def f(x: Foo): Int
        1
      end
      def main: Int
        1
      end
    LUMA
    "t002_undefined_return_type" => [<<~LUMA, "LUMA-T002"],
      def f: Never
        1
      end
      def main: Int
        1
      end
    LUMA
    "t003_uninitialized_read" => [<<~LUMA, "LUMA-T003"],
      def main: Int
        if true
          x = 1
        end
        x
      end
    LUMA
    "t003_while_assignment_not_kept" => [<<~LUMA, "LUMA-T003"],
      def main: Int
        while false
          x = 1
        end
        x
      end
    LUMA
    "t003_short_circuit_rhs_assignment" => [<<~LUMA, "LUMA-T003"],
      def main: Int
        if true && (if true
          x = 1
          true
        else
          x = 2
          false
        end)
          1
        else
          0
        end
        x
      end
    LUMA
    "t004_reassign_other_type" => [<<~LUMA, "LUMA-T004"],
      def main: Int
        x = 1
        x = true
        x
      end
    LUMA
    "t005_duplicate_function" => [<<~LUMA, "LUMA-T005"],
      def f: Int
        1
      end
      def f: Int
        2
      end
      def main: Int
        1
      end
    LUMA
    "t005_duplicate_parameter" => [<<~LUMA, "LUMA-T005"],
      def f(a: Int, a: Int): Int
        a
      end
      def main: Int
        1
      end
    LUMA
    "t005_redeclared_local" => [<<~LUMA, "LUMA-T005"],
      def main: Int
        x: Int = 1
        x: Int = 2
        x
      end
    LUMA
    "t005_builtin_name" => [<<~LUMA, "LUMA-T005"],
      def close_resource(x: Int): Int
        x
      end
      def main: Int
        1
      end
    LUMA
    "t005_constructor_name_function" => [<<~LUMA, "LUMA-T005"],
      def Some: Int
        1
      end
      def main: Int
        1
      end
    LUMA
    "t005_constructor_name_variable" => [<<~LUMA, "LUMA-T005"],
      def main: Int
        Ok = 1
        1
      end
    LUMA
    "t006_if_condition_not_bool" => [<<~LUMA, "LUMA-T006"],
      def main: Int
        if 1
          1
        else
          0
        end
      end
    LUMA
    "t006_while_condition_not_bool" => [<<~LUMA, "LUMA-T006"],
      def main: Int
        while 1
          ()
        end
        0
      end
    LUMA
    "t007_body_type_mismatch" => [<<~LUMA, "LUMA-T007"],
      def f: Int
        true
      end
      def main: Int
        f()
      end
    LUMA
    "t007_return_type_mismatch" => [<<~LUMA, "LUMA-T007"],
      def f: Int
        return true
      end
      def main: Int
        f()
      end
    LUMA
    "t007_return_outside_function" => [<<~LUMA, "LUMA-T007"],
      if true
        return 1
      else
        2
      end
    LUMA
    "t007_missing_return_value" => [<<~LUMA, "LUMA-T007"],
      def f: Int
        return
      end
      def main: Int
        f()
      end
    LUMA
    "t008_if_branches_differ" => [<<~LUMA, "LUMA-T008"],
      def main: Int
        x = if true
          1
        else
          false
        end
        1
      end
    LUMA
    "t008_if_without_else_not_unit" => [<<~LUMA, "LUMA-T008"],
      def main: Int
        if true
          1
        end
        1
      end
    LUMA
    "t009_too_many_arguments" => [<<~LUMA, "LUMA-T009"],
      def f(x: Int): Int
        x
      end
      def main: Int
        f(1, 2)
      end
    LUMA
    "t009_too_few_arguments" => [<<~LUMA, "LUMA-T009"],
      def f(x: Int): Int
        x
      end
      def main: Int
        f()
      end
    LUMA
    "t012_no_main" => [<<~LUMA, "LUMA-T012"],
      def f: Int
        1
      end
    LUMA
    "t012_main_with_parameter" => [<<~LUMA, "LUMA-T012"],
      def main(x: Int): Int
        x
      end
    LUMA
    "t012_main_returns_bool" => [<<~LUMA, "LUMA-T012"],
      def main: Bool
        true
      end
    LUMA
    "t046_undefined_module_colons" => [<<~LUMA, "LUMA-T046"],
      def main: Int
        Foo::bar(1)
      end
    LUMA
    "t046_undefined_module_dot" => [<<~LUMA, "LUMA-T046"],
      def main: Int
        1 + Foo::Bar.baz(1)
      end
    LUMA
    "first_error_wins_in_source_order" => [<<~LUMA, "LUMA-T001"],
      def a: Int
        true + 1
      end
      def main: Int
        y
      end
    LUMA
    "signature_error_before_body_error" => [<<~LUMA, "LUMA-T002"],
      def a(x: Foo): Int
        true + 1
      end
      def main: Int
        1
      end
    LUMA
    "l002_unexpected_char" => [<<~LUMA, "LUMA-L002"],
      def main: Int
        1 @ 2
      end
    LUMA
    "p003_trailing_token" => [<<~LUMA, "LUMA-P003"],
      1 2
    LUMA
    "p001_empty_input" => ["", "LUMA-P001"],
    "p001_unsupported_syntax_after_syntax_error" => [<<~LUMA, "LUMA-P001"]
      def main: Int
        "abc" + (
      end
    LUMA
  }.freeze

  # 範囲外(C1 が「未対応」と表示して非0。stdout は空、成功を装わない)。名前 => [ソース, 未対応の表示に含まれる、最初に見つかった範囲外の構文の名前]。
  # 最初の範囲外は、ソースの先頭から、関数の仮引数の型・戻り型・本体の順に見る。
  UNSUPPORTED = {
    "string_literal" => [<<~LUMA, "文字列リテラル"],
      def main: Int
        s = "abc"
        1
      end
    LUMA
    "string_interpolation" => [<<~'LUMA', "文字列補間"],
      def main: Int
        n = 1
        s = "a#{n}"
        1
      end
    LUMA
    "array_literal" => [<<~LUMA, "配列リテラル"],
      def main: Int
        xs = [1, 2]
        1
      end
    LUMA
    "array_type" => [<<~LUMA, "Array"],
      def main: Int
        xs: Array[Int] = []
        1
      end
    LUMA
    "struct_definition" => [<<~LUMA, "struct"],
      struct P
        x: Int
      end
      def main: Int
        1
      end
    LUMA
    "enum_definition" => [<<~LUMA, "enum"],
      enum E
        A
        B
      end
      def main: Int
        1
      end
    LUMA
    "module_definition" => [<<~LUMA, "module"],
      module M
        def f: Int
          1
        end
      end
      def main: Int
        M::f()
      end
    LUMA
    "require" => [<<~LUMA, "require"],
      require "std/io"
      def main: Int
        1
      end
    LUMA
    "interface_definition" => [<<~LUMA, "interface"],
      interface I
        def f: Int
      end
      def main: Int
        1
      end
    LUMA
    "generic_function" => [<<~LUMA, "ジェネリック"],
      def id[T](x: T): T
        x
      end
      def main: Int
        id[Int](1)
      end
    LUMA
    "case_expression" => [<<~LUMA, "case"],
      def main: Int
        case Some(1)
        in Some(x)
          x
        in None
          0
        end
      end
    LUMA
    "constructor_call" => [<<~LUMA, "コンストラクタ"],
      def main: Int
        x = Some(1)
        1
      end
    LUMA
    "result_return_type" => [<<~LUMA, "Result"],
      def f: Result[Int, Error]
        Ok(1)
      end
      def main: Int
        1
      end
    LUMA
    "defer_statement" => [<<~LUMA, "defer"],
      def main: Int
        defer do
          ()
        end
        1
      end
    LUMA
    "do_block_call" => [<<~LUMA, "do ブロック"],
      def f(n: Int): Int
        n
      end
      def main: Int
        f(1) do
          ()
        end
      end
    LUMA
    "builtin_call" => [<<~LUMA, "組込み関数"],
      def main: Int
        close_resource(1)
        1
      end
    LUMA
    "string_parameter_type" => [<<~LUMA, "String"],
      def f(s: String): Int
        1
      end
      def main: Int
        1
      end
    LUMA
    "main_returns_result" => [<<~LUMA, "Result"],
      def main: Result[Unit, Error]
        Ok(())
      end
    LUMA
    "method_call" => [<<~LUMA, "メソッド呼出し"],
      def main: Int
        x = 1
        x.foo()
        1
      end
    LUMA
    "field_get" => [<<~LUMA, "フィールド参照"],
      def main: Int
        x = 1
        x.foo
      end
    LUMA
    "type_application" => [<<~LUMA, "型適用"],
      def f(x: Int): Int
        x
      end
      def main: Int
        f[Int](1)
      end
    LUMA
    "first_unsupported_wins" => [<<~LUMA, "配列リテラル"]
      def main: Int
        a = [1]
        b = "x"
        1
      end
    LUMA
  }.freeze

  # 範囲内の例(examples/ と bench/ のうち、Int/Bool/Unit だけで書かれたもの)。残りの examples/ は範囲外で「未対応」になる。
  IN_SCOPE_FILES = %w[examples/arithmetic.lm examples/functions.lm examples/egraph.lm examples/egraph_compare.lm
                      examples/mir.lm examples/opt.lm bench/workloads/fib.lm bench/workloads/loop.lm].freeze
end
