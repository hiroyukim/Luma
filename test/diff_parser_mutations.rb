# frozen_string_literal: true

# Issue #66: C1 の Parser(compiler/parser.lm・ast.lm・ast_print.lm)へ入れる、わざとの誤り。差分テスト(C0 との ast・ast --json の比較)が
# 「不一致」を出す(= 検査が働く)ことを、test/integration/sh2_parser_mutation_test.rb と `rake diff:mutate` で確かめる。
# from は、そのファイルで最初に現れる位置が置換される。Stale(from が見つからない)は失敗になるので、ソースを直したらここも直す。
# 分類: 結合規則・優先順位(演算子の取り違え)、単項、非結合の検査、Span(結合・括弧・空の本体)、文字列(エスケープ・補間)、
# elsif の形、型適用・関数型・型パラメータ、整数、診断(code・文言)、範囲外の構文の扱い、出力の形(JSON のキー順・値・表示)。
module DiffParserMutations
  FILES = %w[parser.lm ast.lm ast_print.lm].freeze

  LIST = [
    { name: "binary-left-assoc-becomes-right", file: "parser.lm",
      from: "        right = try(parse_level(st, level + 1))\n        left = NBinary",
      to: "        right = try(parse_level(st, level))\n        left = NBinary" },
    { name: "binary-sub-parsed-as-add", file: "parser.lm",
      from: "return Some(OpSub)", to: "return Some(OpAdd)" },
    { name: "unary-minus-as-plus", file: "parser.lm",
      from: "Ok(NUnary(OpNeg, operand,", to: "Ok(NUnary(OpPos, operand," },
    { name: "non-associative-chain-allowed", file: "parser.lm",
      from: "return Err(error(\"LUMA-P007\", \"comparison operators do not chain; add parentheses\", chained))",
      to: "()" },
    { name: "span-join-uses-first-end", file: "ast.lm",
      from: "a.start_byte, b.end_byte)", to: "a.start_byte, a.end_byte)" },
    { name: "paren-span-excludes-parens", file: "parser.lm",
      from: "Ok(Luma::Ast.with_span(expr, join(open.span, close.span)))", to: "Ok(expr)" },
    { name: "empty-block-span-ends-at-terminator-end", file: "parser.lm",
      from: "terminator.span.start_byte, terminator.span.start_byte)",
      to: "terminator.span.start_byte, terminator.span.end_byte)" },
    { name: "string-escape-n-not-decoded", file: "parser.lm",
      from: "    if c == 110\n      10\n", to: "    if c == 110\n      110\n" },
    { name: "elsif-without-else-block", file: "parser.lm",
      from: "Some(NBlock([nested], sp(nested)))", to: "Some(nested)" },
    { name: "type-application-arguments-replaced-by-call-arguments", file: "parser.lm",
      from: "Ok(NCall(name.lexeme, type_args, args,", to: "Ok(NCall(name.lexeme, args, args," },
    { name: "function-type-params-dropped", file: "parser.lm",
      from: "      params = try(parse_type_list(st))\n    end\n    try(close_paren(st, \"function type\"))",
      to: "      dropped = try(parse_type_list(st))\n    end\n    try(close_paren(st, \"function type\"))" },
    { name: "lowercase-type-param-accepted", file: "parser.lm",
      from: "if first >= 65 && first <= 90", to: "if first >= 65 && first <= 122" },
    { name: "diagnostic-code-p003-as-p001", file: "parser.lm",
      from: "\"LUMA-P003\", \"unexpected \#{describe(t)} after expression\"",
      to: "\"LUMA-P001\", \"unexpected \#{describe(t)} after expression\"" },
    { name: "case-reports-syntax-error-not-unsupported", file: "parser.lm",
      from: "elsif c == Luma::Token.code(TkCase)\n      Err(unsupported",
      to: "elsif c == Luma::Token.code(TkImpl)\n      Err(unsupported" },
    { name: "integer-parsed-in-radix-8", file: "parser.lm",
      from: "v = v * 10 +", to: "v = v * 8 +" },
    { name: "json-line-column-swapped", file: "ast_print.lm",
      from: "member(\"line\", JInt(loc.line)), member(\"column\", JInt(loc.column))]",
      to: "member(\"column\", JInt(loc.column)), member(\"line\", JInt(loc.line))]" },
    { name: "json-int-value-as-number", file: "ast_print.lm",
      from: "Some(JStr(\"\#{v}\"))", to: "Some(JInt(v))" },
    { name: "text-str-not-inspected", file: "ast_print.lm",
      from: "\"Str(\#{Luma::Inspect.string(v)})\"", to: "\"Str(\#{v})\"" }
  ].freeze
end
