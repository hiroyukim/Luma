# frozen_string_literal: true

# Issue #66(SH2): Parser 前半の差分テストで使う入力(バイト列そのまま)。C0 の観察結果(ast・ast --json)を基準に C1 と比べる。
# 根拠: docs/spec/self_hosting.md 7節(SH2)、Issue #66 の「必要なテスト」(優先順位・結合・空入力・余剰入力・深い入れ子・各構文エラー)。
# 診断・出力の期待値は、別に test/integration/sh2_parser_expectations_test.rb で手で固定する(C0 の出力をなぞるだけにしない)。
module DiffParserInputs # rubocop:disable Metrics/ModuleLength -- 行数の大半は、検査対象のLumaソースの表(データ)
  NESTED = "#{'(' * 60}1#{')' * 60}".freeze
  LONG_CHAIN = (%w[1] * 200).join(" +\n  ").freeze

  # 範囲内: C0 が受理する入力と、C0 が構文エラーにする入力(診断が C0 と一致すること)。
  SOURCES = {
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

  # 範囲外(次の Issue): C1 は「未対応」と明示して非0で終わる。C0 は通常どおり受理または診断。
  UNSUPPORTED = {
    "struct_def" => "struct P\n  x: Int\nend\n",
    "enum_def" => "enum E\n  A\n  B(Int)\nend\n",
    "module_def" => "module M\n  def f: Int\n    1\n  end\nend\n",
    "require_stmt" => "require \"std/io\"\ndef main: Int\n  0\nend\n",
    "interface_def" => "interface I\n  def f: Int\nend\n",
    "impl_def" => "impl I for P\nend\n",
    "case_expr" => "def f(e: E): Int\n  case e\n  in A\n    1\n  end\nend\n",
    "defer_stmt" => "def f: Int\n  defer do\n    1\n  end\n  0\nend\n",
    "do_block_on_call" => "def f: Int\n  g(1) do |x|\n    x\n  end\nend\n",
    "do_block_on_method" => "def f: Int\n  xs.each do |x|\n    x\n  end\n  0\nend\n",
    "qualified_call" => "def main: Int\n  Std::IO.puts(\"a\")\n  0\nend\n",
    "struct_new" => "def f: Int\n  p = P.new(x: 1)\n  0\nend\n",
    "def_after_def_then_struct" => "def f: Int\n  1\nend\nstruct P\n  x: Int\nend\n"
  }.freeze

  # 範囲内で、構文エラーとして C0 と同じ診断が出る入力の、手で決めた期待値(code と開始位置 行:列)。
  # 位置は ADR 0009 の規則(P001=読めない式のトークン、P003=余剰トークン等)と C0 の Parser のソースから読んだ値で、C0 の出力のコピーではない。
  EXPECTED_ERRORS = {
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
end
