# frozen_string_literal: true

# Issue #66(SH2): Parser 前半の差分テストで使う入力(バイト列そのまま)。C0 の観察結果(ast・ast --json)を基準に C1 と比べる。
# 根拠: docs/spec/self_hosting.md 7節(SH2)、Issue #66 の「必要なテスト」(優先順位・結合・空入力・余剰入力・深い入れ子・各構文エラー)。
# 診断・出力の期待値は、別に test/integration/sh2_parser_expectations_test.rb で手で固定する(C0 の出力をなぞるだけにしない)。
module DiffParserInputs # rubocop:disable Metrics/ModuleLength -- 行数の大半は、検査対象のLumaソースの表(データ)
  NESTED = "#{'(' * 60}1#{')' * 60}".freeze
  LONG_CHAIN = (%w[1] * 200).join(" +\n  ").freeze

  # 範囲内: C0 が受理する入力と、C0 が構文エラーにする入力(診断が C0 と一致すること)。
  FRONT_HALF = {
    # 優先順位・結合規則・括弧・単項(ADR 0005)
    "precedence" => "1 + 2 * 3\n",
    "left_assoc_sub" => "1 - 2 - 3 - 4\n",
    "left_assoc_div_rem" => "100 / 5 % 3 * 2\n",
    "logic_levels" => "a || b && c == d + 1 * 2\n",
    "short_circuit_chain" => "a && b && c || d || e\n",
    "unary_stack" => "- - + - 1\n",
    "unary_binds_tighter" => "- 2 * 3 + - 4\n",
    "paren_override" => "(1 + 2) * (3 - 4) / (5 % 6)\n",
    "paren_span" => "((1))\n",
    "deep_nesting" => "#{NESTED}\n",
    "deep_unary" => "#{'- ' * 60}1\n",
    "long_chain_with_newlines" => "#{LONG_CHAIN}\n",
    "comparison_in_parens" => "(1 < 2) == (3 >= 2)\n",
    "unit_literal" => "()\n",
    "unit_nested_paren" => "(())\n",
    "bool_literals" => "true && false || true\n",
    "huge_integer" => "123456789012345678901234567890123456789012345678901234567890 + 007\n",
    # 空入力・余剰入力・構文エラー
    "empty" => "",
    "only_comment" => "# nothing\n",
    "only_separators" => ";;\n\n;\n",
    "extra_after_expression" => "1 2\n",
    "extra_after_expression_semicolon" => "1; 2\n",
    "missing_operand" => "1 +\n",
    "missing_operand_eof" => "1 +",
    "unclosed_paren" => "(1 + 2\n",
    "unclosed_paren_multiline" => "(1 +\n  2\n",
    "stray_rparen" => "1 + 2)\n",
    "non_assoc_equality" => "1 == 2 == 3\n",
    "non_assoc_relational" => "1 < 2 < 3\n",
    "non_assoc_mixed_ok" => "1 < 2 == 3 < 4\n",
    "relational_then_equal_chain" => "1 != 2 == 3\n",
    "paren_newline_continues" => "(1\n +\n 2\n)\n",
    "assign_at_top_level" => "x = 1\n",
    # if 式
    "if_expression" => "if 1 < 2\n  3\nelse\n  4\nend\n",
    "if_elsif_chain" => "if a\n  1\nelsif b\n  2\nelsif c\n  3\nelse\n  4\nend\n",
    "if_without_else" => "if a\n  1\nend\n",
    "if_empty_branches" => "if a\nelse\nend\n",
    "if_missing_end" => "if a\n  1\n",
    "if_missing_separator" => "if a 1\nend\n",
    "if_unexpected_after_statement" => "if a\n  1 2\nend\n",
    # 文字列
    "string_plain" => "\"hello\"\n",
    "string_escapes" => "\"a\\nb\\t\\\"c\\\\d\\\#{x}\"\n",
    "string_interp" => "\"a\#{1 + 2}b\#{x}\"\n",
    "string_nested_interp" => "\"a\#{\"b\#{1}c\"}d\"\n",
    "string_multibyte" => "\"あいう😀\#{1}é\"\n",
    "string_empty" => "\"\"\n",
    "string_unclosed_interp_expr" => "\"a\#{1 +}\"\n",
    # 呼出し・型適用・後置(フィールド・メソッド・添字)
    "call_no_args" => "f()\n",
    "call_args" => "f(1, g(2), 3 + 4)\n",
    "call_type_args" => "id[Int](1)\n",
    "call_type_args_nested" => "f[Array[Int], Result[Int, String]](xs)\n",
    "index_then_paren_is_type_app" => "a[1](2)\n",
    "index_plain" => "a[1][2 + 3]\n",
    "method_call" => "xs.push(1)\n",
    "method_chain" => "xs.set(0, 1).len()\n",
    "field_get" => "p.x.y\n",
    "call_unclosed" => "f(1, 2\n",
    "call_trailing_comma" => "f(1,)\n",
    "dot_without_name" => "a.\n",
    "array_literal" => "[1, 2, 3]\n",
    "array_empty" => "[]\n",
    "array_nested_multiline" => "[1,\n 2,\n [3, 4]]\n",
    "array_trailing_comma" => "[1, 2,]\n",
    "array_unclosed" => "[1, 2\n",
    "try_expression" => "try(f(1)) + 1\n",
    "try_without_paren" => "try f(1)\n",
    # def・文・型注釈
    "def_minimal" => "def main: Int\n  0\nend\n",
    "def_empty_body" => "def f: Unit\nend\n",
    "def_params" => "def add(a: Int, b: Int): Int\n  a + b\nend\n",
    "def_generic" => "def id[T](x: T): T\n  x\nend\n",
    "def_generic_lowercase_param" => "def id[t](x: t): t\n  x\nend\n",
    "def_function_type" => "def apply(f: (Int, Bool) -> String, n: Int): Int\n  n\nend\n",
    "def_function_type_nested" => "def g(f: (Array[Int]) -> (Int) -> Int): Int\n  0\nend\n",
    "def_statements" => "def f(n: Int): Int\n  s: Int = 0\n  i = 0\n  while i < n\n    s = s + i\n    i = i + 1\n  " \
                        "end\n  return s\nend\n",
    "def_return_bare" => "def f: Unit\n  return\nend\n",
    "def_return_in_if" => "def f(x: Int): Int\n  if x < 0\n    return 0 - x\n  end\n  x\nend\n",
    "def_semicolons" => "def f: Int; 1; 2; end\n",
    "def_two_defs" => "def a: Int\n  1\nend\n\ndef b: Int\n  a()\nend\n",
    "def_array_types" => "def f(xs: Array[Int], m: Map[String, Array[Int]]): Int\n  xs[0]\nend\n",
    "def_declare_array" => "def f: Int\n  xs: Array[Int] = [1, 2]\n  xs.push(3)\n  xs.len()\nend\n",
    "def_assign_newline_after_eq" => "def f: Int\n  x =\n    1\n  x\nend\n",
    "def_declare_newline_after_eq" => "def f: Int\n  x: Int =\n    1\n  x\nend\n",
    "def_multiline_call" => "def f: Int\n  g(1,\n    2)\nend\n",
    "def_while_in_expr_position" => "def f: Int\n  while true\n    1\n  end\n  0\nend\n",
    "def_crlf" => "def main: Int\r\n  x = 1\r\n  \"あ\#{x}\"\r\n  x\r\nend\r\n",
    "def_comment_multibyte" => "# 日本語 😀\ndef main: Int\n  # コメント\n  1\nend\n",
    "def_missing_colon" => "def f Int\n  1\nend\n",
    "def_missing_end" => "def f: Int\n  1\n",
    "def_missing_return_type" => "def f:\n  1\nend\n",
    "def_unclosed_params" => "def f(a: Int: Int\n  1\nend\n",
    "def_param_without_type" => "def f(a): Int\n  1\nend\n",
    "def_header_no_separator" => "def f: Int 1\nend\n",
    "def_nested_def" => "def f: Int\n  def g: Int\n    1\n  end\n  1\nend\n",
    "def_nested_struct_keyword" => "def f: Int\n  struct\nend\n",
    "def_nested_enum_keyword" => "def f: Int\n  enum\nend\n",
    "def_nested_module_keyword" => "def f: Int\n  module\nend\n",
    "def_declare_missing_assign" => "def f: Int\n  x: Int\n  1\nend\n",
    "def_type_args_unclosed" => "def f(x: Array[Int): Int\n  1\nend\n",
    "def_after_expression" => "def f: Int\n  1\nend\n1\n",
    "def_then_garbage" => "def f: Int\n  1\nend\nx\n",
    "def_end_without_separator" => "def f: Int\n  1\nend 2\n",
    "stray_end" => "end\n",
    "stray_else" => "else\n",
    "keyword_in_expression" => "1 + while\n"
  }.freeze

  # 後半の構文の入れ子(30段。VM の呼出し深さの上限の手前で、C0 と同じ木になる。上限は ADR 0084)。
  NESTED_CASE = "#{"case e\nin A\n" * 30}1\n#{"end\n" * 30}".freeze
  NESTED_DO = "#{"f() do\n" * 30}1\n#{"end\n" * 30}".freeze

  # Parser 後半(Issue #66 の後半、ADR 0084)。前半では「未対応」と明示していた構文(struct・enum・module・require・interface・impl・
  # case/in・defer・do ブロック・`A::b`・`Name.new(...)`)と、その構文エラー入力。範囲内で、C0 と完全に一致しなければならない。
  BACK_HALF = {
    "struct_def" => "struct P\n  x: Int\nend\n",
    "struct_empty" => "struct E\nend\n",
    "struct_fields_generic_types" => "struct Q\n  xs: Array[Int]\n  f: (Int) -> Bool\n  m: Map[String, Int]\nend\n",
    "struct_semicolons" => "struct P; x: Int; y: Int; end\n",
    "enum_def" => "enum E\n  A\n  B(Int)\nend\n",
    "enum_generic" => "enum Opt[T]\n  Nothing\n  Just(T)\nend\n",
    "enum_two_params" => "enum Res[T, E]\n  Ok(T)\n  Err(E)\nend\n",
    "enum_empty" => "enum E\nend\n",
    "enum_multi_args" => "enum S\n  R(Int, Int)\n  P(Array[Int], (Int) -> Int)\nend\n",
    "module_def" => "module M\n  def f: Int\n    1\n  end\nend\n",
    "module_qualified_name" => "module Std::IO\n  def f: Int\n    1\n  end\n  def g(a: Int): Int\n    a\n  end\nend\n",
    "module_empty" => "module M\nend\n",
    "require_stmt" => "require \"std/io\"\ndef main: Int\n  0\nend\n",
    "require_escapes" => "require \"a\\n\\\"b\"\n",
    "require_multibyte" => "require \"日本語/😀\"\n",
    "require_many" => "require \"a\"\nrequire \"b\"\nrequire \"c\"\n",
    "interface_def" => "interface I\n  def f: Int\n  def g(a: Int, b: Bool): I\nend\n",
    "interface_empty" => "interface I\nend\n",
    "impl_def" => "impl I for P\n  def f: Int\n    1\n  end\nend\n",
    "impl_empty" => "impl I for P\nend\n",
    "impl_for_generic_type" => "impl I for Array[Int]\n  def f: Int\n    1\n  end\nend\n",
    "all_definitions_mixed" =>
      "require \"std/io\"\n\nstruct P\n  x: Int\nend\n\nenum E\n  A\n  B(P)\nend\n\n" \
      "interface I\n  def f: Int\nend\n\nimpl I for P\n  def f: Int\n    self.x\n  end\nend\n\n" \
      "module M\n  def g: Int\n    1\n  end\nend\n\ndef main: Int\n  M::g()\nend\n",
    "case_expr" => "def f(e: E): Int\n  case e\n  in A\n    1\n  end\nend\n",
    "case_with_else_and_bindings" =>
      "def f(e: E): Int\n  case e\n  in A\n    1\n  in B(x, _)\n    x\n  else\n    2\n  end\nend\n",
    "case_empty_arm_bodies" => "def f(e: E): Int\n  case e\n  in A\n  in B(x)\n  else\n  end\n  0\nend\n",
    "case_top_level_expression" => "case e\nin A\n  1\nend\n",
    "case_nested" => "def f(a: E, b: E): Int\n  case a\n  in A\n    case b\n    in B\n      1\n    end\n  end\nend\n",
    "case_nested_deep" => NESTED_CASE,
    "do_nested_deep" => NESTED_DO,
    "case_in_parens" => "(case e\nin A\n  1\nend)\n",
    "case_as_call_argument" => "f(case e\nin A\n  1\nend, 2)\n",
    "case_subject_expression" => "case f(1) + 2\nin A\n  1\nend\n",
    "case_semicolons" => "case e; in A; 1; else; 2; end\n",
    "defer_stmt" => "def f: Int\n  defer do\n    1\n  end\n  0\nend\n",
    "defer_two" => "def f: Int\n  defer do\n    a()\n  end\n  defer do\n    b()\n  end\n  0\nend\n",
    "defer_empty" => "def f: Int\n  defer do\n  end\n  0\nend\n",
    "do_block_on_call" => "def f: Int\n  g(1) do |x|\n    x\n  end\nend\n",
    "do_block_on_method" => "def f: Int\n  xs.each do |x|\n    x\n  end\n  0\nend\n",
    "do_block_two_params" => "xs.each_with_index do |x, i|\n  x\nend\n",
    "do_block_no_params" => "xs.each do\n  1\nend\n",
    "do_block_call_no_args" => "f() do\n  1\nend\n",
    "do_block_method_with_args" => "xs.fold(0) do |acc, x|\n  acc + x\nend\n",
    "do_block_nested" => "xs.each do |x|\n  ys.each do |y|\n    x + y\n  end\nend\n",
    "do_block_in_args_of_outer" => "f(g(1) do |x|\n  x\nend)\n",
    "do_block_on_next_line_is_not_attached" => "f(1)\ndo\n",
    "do_block_param_newline_in_parens" => "f(xs.each do\n  |x|\n  x\nend)\n",
    "qualified_call" => "def main: Int\n  Std::IO.puts(\"a\")\n  0\nend\n",
    "qualified_double_colon_call" => "M::f(1, 2)\n",
    "qualified_nested_module_call" => "Std::IO::f(1)\n",
    "qualified_with_type_args" => "M::f[Int](1)\n",
    "qualified_in_expression" => "1 + M::f(2) * Std::IO.g(3)\n",
    "struct_new" => "def f: Int\n  p = P.new(x: 1)\n  0\nend\n",
    "struct_new_multiline" => "P.new(x: 1,\n  y: 2 + 3)\n",
    "struct_new_empty" => "P.new()\n",
    "struct_new_field_get" => "P.new(x: 1).x\n",
    "struct_new_in_parens" => "(P.new(x: 1))\n",
    "struct_new_nested" => "P.new(a: Q.new(b: 1), c: [1, 2])\n",
    "new_without_call_is_field" => "P.new\n",
    "struct_new_space_before_paren" => "P.new (x: 1)\n",
    "try_qualified" => "try(M::f(1))\n",
    # 後半の構文エラー(診断の code・位置・文言が C0 と一致すること)
    "struct_missing_name" => "struct\nend\n",
    "struct_no_separator" => "struct P x: Int\nend\n",
    "struct_field_missing_colon" => "struct P\n  x Int\nend\n",
    "struct_field_no_separator" => "struct P\n  x: Int y: Int\nend\n",
    "struct_missing_end" => "struct P\n  x: Int\n",
    "struct_field_bad_type" => "struct P\n  x: 1\nend\n",
    "enum_missing_name" => "enum\nend\n",
    "enum_lowercase_type_param" => "enum E[t]\n  A\nend\n",
    "enum_variant_no_separator" => "enum E\n  a b\nend\n",
    "enum_unclosed_variant_args" => "enum E\n  A(Int\nend\n",
    "enum_empty_variant_args" => "enum E\n  A()\nend\n",
    "enum_variant_not_identifier" => "enum E\n  1\nend\n",
    "enum_missing_end" => "enum E\n  A\n",
    "module_lowercase_name" => "module m\nend\n",
    "module_lowercase_segment" => "module A::b\nend\n",
    "module_space_before_colons" => "module A ::B\nend\n",
    "module_space_after_colons" => "module A:: B\nend\n",
    "module_dangling_colons" => "module A::\nend\n",
    "module_non_def_member" => "module M\n  struct P\n  end\nend\n",
    "module_missing_end" => "module M\n  def f: Int\n    1\n  end\n",
    "module_member_no_separator" => "module M\n  def f: Int\n    1\n  end def g: Int\n  end\nend\n",
    "require_non_string" => "require 1\n",
    "require_interpolated" => "require \"a\#{b}\"\n",
    "require_missing_path" => "require\n",
    "require_no_separator_after" => "require \"a\" 1\n",
    "interface_lowercase_name" => "interface i\nend\n",
    "interface_non_def_member" => "interface I\n  1\nend\n",
    "interface_member_with_body" => "interface I\n  def f: Int\n    1\n  end\nend\n",
    "interface_sig_missing_colon" => "interface I\n  def f\nend\n",
    "interface_missing_end" => "interface I\n  def f: Int\n",
    "impl_missing_for" => "impl I Q\nend\n",
    "impl_lowercase_interface" => "impl i for P\nend\n",
    "impl_non_def_member" => "impl I for P\n  struct\nend\n",
    "impl_header_no_separator" => "impl I for P def f: Int\nend\n",
    "impl_missing_end" => "impl I for P\n  def f: Int\n    1\n  end\n",
    "case_missing_end" => "case e\n  1\nend\n",
    "case_subject_no_separator" => "case e in A\nend\n",
    "case_underscore_pattern" => "case e\nin _\n  1\nend\n",
    "case_nested_pattern" => "case e\nin A(B(x))\nend\n",
    "case_literal_pattern" => "case e\nin A(1)\nend\n",
    "case_unclosed_pattern" => "case e\nin A(x\nend\n",
    "case_pattern_not_identifier" => "case e\nin 1\nend\n",
    "case_arm_no_separator" => "case e\nin A 1\nend\n",
    "case_eof_in_arm" => "case e\nin A\n  1\n",
    "case_missing_subject" => "case\nin A\nend\n",
    "defer_without_do" => "def f: Unit\n  defer 1\nend\n",
    "defer_missing_end" => "def f: Unit\n  defer do\n    1\n",
    "defer_at_top_level" => "defer do\n  1\nend\n",
    "do_unclosed_params" => "xs.each do |x\n  1\nend\n",
    "do_param_not_identifier" => "xs.each do |1|\nend\n",
    "do_missing_end" => "xs.each do\n  1\n",
    "do_empty_pipes" => "xs.each do ||\n  1\nend\n",
    "qualified_without_call" => "Std::IO.puts\n",
    "qualified_without_call_double_colon" => "M::f\n",
    "qualified_space_after_colons" => "Std:: IO.f(1)\n",
    "qualified_space_before_colons" => "Std ::IO.f(1)\n",
    "qualified_space_around_dot" => "Std::IO .f(1)\n",
    "qualified_dangling" => "M::\n",
    "qualified_member_not_identifier" => "M::1\n",
    "struct_new_missing_colon" => "P.new(x 1)\n",
    "struct_new_positional" => "P.new(1)\n",
    "struct_new_unclosed" => "P.new(x: 1\n",
    "struct_new_trailing_comma" => "P.new(x: 1,)\n",
    "struct_new_in_definition_position" => "struct P\n  x: Int\nend\nP.new(x: 1)\n",
    "def_inside_case_arm" => "case e\nin A\n  def f: Int\n  end\nend\n",
    "enum_inside_def_is_p006" => "def f: Int\n  enum E\n  end\nend\n",
    "require_inside_def" => "def f: Int\n  require \"a\"\nend\n",
    "interface_inside_def" => "def f: Int\n  interface I\n  end\nend\n",
    "impl_inside_def" => "def f: Int\n  impl I for P\n  end\nend\n"
  }.freeze

  # 境界つき型パラメータ(Issue #83、ADR 0080・0085)。C0 が受理する形と、P008・P009・P005・P002 の診断入力。
  BOUNDS = {
    "bound_single" => "def f[T: Shape](x: T): Int\n  1\nend\n",
    "bound_two" => "def copy[R: Reader, W: Writer](r: R, w: W): Int\n  1\nend\n",
    "bound_unbounded_first" => "def g[U, T: Shape](x: T, y: U): Int\n  1\nend\n",
    "bound_only_second" => "def g[U, V, T: Shape](x: T): Int\n  1\nend\n",
    "bound_multiline" => "def f[\n  T: Shape\n](x: T): Int\n  1\nend\n",
    "bound_no_params" => "def f[T: Shape]: Int\n  1\nend\n",
    "bound_three" => "def f[A: X, B: Y, C: Z](a: A): Int\n  1\nend\n",
    "bound_multibyte_span" => "def f[T: Shape](x: T): String\n  \"あ\"\nend\n",
    "bound_plus" => "def f[T: A + B](x: T): Int\n  1\nend\n",
    "bound_comma_second" => "def f[T: A, B](x: T): Int\n  1\nend\n",
    "bound_unbounded_after_bound" => "def f[T: A, U, V: C](x: T): Int\n  1\nend\n",
    "bound_unbounded_after_newline" => "def f[T: A,\n  U](x: T): Int\n  1\nend\n",
    "bound_with_args" => "def f[T: Box[Int]](x: T): Int\n  1\nend\n",
    "bound_function_type" => "def f[T: (Int) -> Int](x: T): Int\n  1\nend\n",
    "bound_missing_name" => "def f[T: ](x: T): Int\n  1\nend\n",
    "bound_missing_param" => "def f[: A](x: Int): Int\n  1\nend\n",
    "bound_literal" => "def f[T: 1](x: T): Int\n  1\nend\n",
    "bound_lowercase_param" => "def f[t: A](x: Int): Int\n  1\nend\n",
    "bound_unclosed" => "def f[T: A(x: Int): Int\n  1\nend\n",
    "bound_enum_rejected" => "enum E[T: X]\n  A\nend\n",
    "bound_duplicate_name" => "def f[T: A, T: B](x: T): Int\n  1\nend\n",
    "bound_comma_then_newline_bound" => "def f[T: A,\n  U: B](x: T): Int\n  1\nend\n",
    "bound_comma_eof" => "def f[T: A,"
  }.freeze

  # 前半の「範囲外」は、後半の実装(ADR 0084)で無くなった。C1 の Parser が「未対応」と明示する構文は、今は無い。
  # (差分テスト基盤の「範囲外」の仕組み自体は、将来の構文追加に備えて残す。)
  UNSUPPORTED = {}.freeze

  # 範囲内の全入力(前半・後半。名前は一意)。
  SOURCES = FRONT_HALF.merge(BACK_HALF).merge(BOUNDS).freeze

  # 範囲内で、構文エラーとして C0 と同じ診断が出る入力の、手で決めた期待値(code と開始位置 行:列)。
  # 位置は ADR 0009 の規則(P001=読めない式のトークン、P003=余剰トークン等)と C0 の Parser のソースから読んだ値で、C0 の出力のコピーではない。
  EXPECTED_ERRORS = {
    # 境界(ADR 0085): P008=複数の境界(`+` の位置、境界の後の境界なしの型パラメータの名前の位置)、P009=境界の型の先頭、
    # P005=期待したトークンの位置、P002=enum は境界を受け付けず `]` を期待する位置(`:`)
    "bound_plus" => ["LUMA-P008", "1:12"],
    "bound_comma_second" => ["LUMA-P008", "1:13"],
    "bound_unbounded_after_bound" => ["LUMA-P008", "1:13"],
    "bound_unbounded_after_newline" => ["LUMA-P008", "2:3"],
    "bound_with_args" => ["LUMA-P009", "1:10"],
    "bound_function_type" => ["LUMA-P009", "1:10"],
    "bound_missing_name" => ["LUMA-P005", "1:10"],
    "bound_missing_param" => ["LUMA-P005", "1:7"],
    "bound_literal" => ["LUMA-P005", "1:10"],
    "bound_enum_rejected" => ["LUMA-P002", "1:9"],
    "bound_comma_eof" => ["LUMA-P008", "1:12"],
    "empty" => ["LUMA-P001", "1:1"],
    "extra_after_expression" => ["LUMA-P003", "1:3"],
    "missing_operand" => ["LUMA-P001", "2:1"],
    "unclosed_paren" => ["LUMA-P002", "2:1"],
    "stray_rparen" => ["LUMA-P003", "1:6"],
    "non_assoc_relational" => ["LUMA-P007", "1:7"],
    "if_missing_end" => ["LUMA-P004", "3:1"],
    "if_missing_separator" => ["LUMA-P005", "1:6"],
    "if_unexpected_after_statement" => ["LUMA-P003", "2:5"],
    "def_missing_colon" => ["LUMA-P005", "1:7"],
    "def_missing_end" => ["LUMA-P004", "3:1"],
    "def_after_expression" => ["LUMA-P006", "4:1"],
    "def_nested_def" => ["LUMA-P006", "2:3"],
    "def_declare_missing_assign" => ["LUMA-P005", "2:9"],
    "array_unclosed" => ["LUMA-P002", "2:1"],
    "call_trailing_comma" => ["LUMA-P001", "1:5"]
  }.freeze

  # 変異テストで使う入力(各変異が通る経路を含む)。
  MUTATION = %w[precedence left_assoc_sub unary_stack paren_span unit_literal if_elsif_chain if_empty_branches
                string_escapes string_nested_interp call_type_args field_get try_expression def_generic
                def_generic_lowercase_param def_function_type def_statements non_assoc_relational unclosed_paren
                extra_after_expression def_missing_end def_nested_def huge_integer logic_levels].freeze

  # 後半の変異テスト(ADR 0084)で使う入力。後半の各変異が通る経路を含む。
  BACK_MUTATION = %w[struct_new_multiline enum_generic case_with_else_and_bindings case_empty_arm_bodies
                     case_underscore_pattern case_in_parens do_block_two_params do_block_on_call
                     qualified_nested_module_call qualified_space_before_colons module_lowercase_name
                     require_interpolated impl_missing_for defer_without_do impl_def require_stmt
                     bound_single bound_two bound_unbounded_first bound_plus bound_comma_second
                     bound_unbounded_after_bound bound_with_args bound_missing_name bound_duplicate_name
                     bound_comma_then_newline_bound].freeze
end
