# frozen_string_literal: true

# Issue #66: C1 の Parser(compiler/parser.lm・ast.lm・ast_print.lm)へ入れる、わざとの誤り。差分テスト(C0 との ast・ast --json の比較)が
# 「不一致」を出す(= 検査が働く)ことを、test/integration/sh2_parser_mutation_test.rb と `rake diff:mutate` で確かめる。
# from は、そのファイルで最初に現れる位置が置換される。Stale(from が見つからない)は失敗になるので、ソースを直したらここも直す。
# 分類: 結合規則・優先順位(演算子の取り違え)、単項、非結合の検査、Span(結合・括弧・空の本体)、文字列(エスケープ・補間)、
# elsif の形、型適用・関数型・型パラメータ、整数、診断(code・文言)、出力の形(JSON のキー順・値・表示)。
# Parser 後半(ADR 0084): 構造体の生成・列挙型の型パラメータ・case の腕(else・空の腕・`_`・括弧の Span)・do ブロック(引数・Span)・
# 修飾名(区切り・空白の検査・Span)・モジュール名・require の補間・impl の `for`・defer の `do`・後半の出力(params・interface・value・else の表示)。
module DiffParserMutations # rubocop:disable Metrics/ModuleLength -- 行数の大半は、変異の表(データ)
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
      from: "Ok(NCall(name, type_args, args,", to: "Ok(NCall(name, args, args," },
    { name: "function-type-params-dropped", file: "parser.lm",
      from: "      params = try(parse_type_list(st))\n    end\n    try(close_paren(st, \"function type\"))",
      to: "      dropped = try(parse_type_list(st))\n    end\n    try(close_paren(st, \"function type\"))" },
    { name: "lowercase-type-param-accepted", file: "parser.lm",
      from: "if first >= 65 && first <= 90", to: "if first >= 65 && first <= 122" },
    { name: "diagnostic-code-p003-as-p001", file: "parser.lm",
      from: "\"LUMA-P003\", \"unexpected \#{describe(t)} after expression\"",
      to: "\"LUMA-P001\", \"unexpected \#{describe(t)} after expression\"" },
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

  # Parser 後半(ADR 0084)の変異。変異ごとにC1を作り直して全入力を比べるので、後半の変異は後半の入力(`DiffParserInputs::BACK_MUTATION`)だけで
  # 比べる(前半の入力は後半の構文を通らないので、検出に効かない。時間を半分にする)。
  BACK_LIST = [
    { name: "struct-new-span-ends-at-name", file: "parser.lm",
      from: "Ok(NStructNew(name.lexeme, inits, join(name.span, close.span)))",
      to: "Ok(NStructNew(name.lexeme, inits, name.span))" },
    { name: "enum-type-params-dropped", file: "parser.lm",
      from: "      params = try(parse_type_params(st))\n    end\n    try(require_separator(st, \"after the enum",
      to: "      dropped = try(parse_type_params(st))\n    end\n    try(require_separator(st, \"after the enum" },
    { name: "case-else-arm-gets-a-pattern", file: "parser.lm",
      from: "Ok(NCaseArm(None, body,", to: "Ok(NCaseArm(Some(NBinding(\"else\", keyword.span)), body," },
    { name: "case-empty-arm-span-uses-empty-body", file: "parser.lm",
      from: "if stmts.len() == 0\n        head", to: "if stmts.len() == 99\n        head" },
    { name: "case-underscore-pattern-allowed", file: "parser.lm",
      from: "lexeme_is(head, \"_\")", to: "lexeme_is(head, \"__\")" },
    { name: "case-paren-span-not-rewrapped", file: "ast.lm",
      from: "    in NCase(subject, arms, _)\n      NCase(subject, arms, s)",
      to: "    in NCase(subject, arms, old)\n      NCase(subject, arms, old)" },
    { name: "do-block-params-dropped", file: "parser.lm",
      from: "    params = try(parse_block_params(st))\n    saved",
      to: "    params: Array[Node] = []\n    dropped = try(parse_block_params(st))\n    saved" },
    { name: "call-block-span-ignored", file: "parser.lm",
      from: "join(name_span, end_span(block, close.span))", to: "join(name_span, close.span)" },
    { name: "qualified-name-joined-with-dot", file: "parser.lm",
      from: "qualified = \"\#{qualified}::\#{last.lexeme}\"", to: "qualified = \"\#{qualified}.\#{last.lexeme}\"" },
    { name: "qualified-space-before-colons-allowed", file: "parser.lm",
      from: "adjacent = colons.span.start_byte == module_token.span.end_byte && member.span",
      to: "adjacent = true && member.span" },
    { name: "module-lowercase-name-accepted", file: "parser.lm",
      from: "if starts_upper(t.lexeme)\n      Ok(t.lexeme)", to: "if true\n      Ok(t.lexeme)" },
    { name: "require-interpolation-allowed", file: "parser.lm",
      from: "Err(error_at(\"LUMA-P005\", \"the path of 'require' must not use interpolation\", sp(path)))",
      to: "Ok(NRequire(\"\", sp(path), join(keyword.span, sp(path))))" },
    { name: "impl-for-not-required", file: "parser.lm",
      from: "|| lexeme_is(marker, \"for\") == false", to: "|| false" },
    { name: "defer-without-do-accepted", file: "parser.lm",
      from: "try(expect(st, TkDo, \"'do' after 'defer'\"))", to: "()" },
    { name: "json-enum-params-missing", file: "ast_print.lm",
      from: "Some(member(\"params\", JArr(items)))", to: "None" },
    { name: "json-impl-interface-key-renamed", file: "ast_print.lm",
      from: "member(\"interface\", JStr(iface))", to: "member(\"iface\", JStr(iface))" },
    { name: "json-require-value-missing", file: "ast_print.lm",
      from: "in NRequire(path, _, _)\n      Some(JStr(path))", to: "in NRequire(path, _, _)\n      None" },
    { name: "text-case-else-label-changed", file: "ast_print.lm",
      from: "in None\n      \"else\"", to: "in None\n      \"Else\"" },
    # 境界つき型パラメータ(Issue #83、ADR 0085)
    { name: "bound-dropped-from-def", file: "parser.lm",
      from: "bounds.push(Some(bound))", to: "bounds.push(None)" },
    { name: "bound-plus-not-rejected", file: "parser.lm",
      from: "    if at(st, TkPlus)\n", to: "    if at(st, TkPlus) && false\n" },
    { name: "bound-unbounded-after-bound-accepted", file: "parser.lm",
      from: "if previous_bounded\n        try(", to: "if previous_bounded && false\n        try(" },
    { name: "bound-with-arguments-accepted", file: "parser.lm",
      from: "if is_plain_type_ref(bound)", to: "if true" },
    { name: "bound-lookahead-starts-at-current-token", file: "parser.lm",
      from: "j = pos(st) + 1\n    nl =", to: "j = pos(st)\n    nl =" },
    { name: "bound-children-omit-bound-type-ref", file: "ast_print.lm",
      from: "out = concat(concat(present(bounds), params), [ret, body])", to: "out = concat(params, [ret, body])" },
    { name: "text-bound-label-dropped", file: "ast_print.lm",
      from: "out = \"\#{out}, \#{xs[i]}: \#{to_text(b)}\"", to: "out = \"\#{out}, \#{xs[i]}\"" },
    { name: "json-bounds-never-emitted", file: "ast_print.lm",
      from: "if keys.len() == 0\n      return None", to: "if keys.len() >= 0\n      return None" },
    { name: "json-bounds-duplicate-name-keeps-first", file: "ast_print.lm",
      from: "values.set(at, value)", to: "values.set(at, values[at])" }
  ].freeze

  BACK_NAMES = BACK_LIST.map { |attrs| attrs.fetch(:name) }.freeze
  ALL = (LIST + BACK_LIST).freeze

  # 変異の対象のコーパス・形態: 後半の変異は :parser_back、Parser のファイルへの他の変異は :parser、それ以外(Lexer・出力)は :lexer。
  def self.suite_of(name, file)
    return :parser_back if BACK_NAMES.include?(name)

    FILES.include?(file) ? :parser : :lexer
  end
end
