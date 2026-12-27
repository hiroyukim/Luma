# frozen_string_literal: true

# Issue #84(開発基盤、ADR 0090): 変異ごとの「手がかりの入力」。全入力で比べたとき、その変異で不一致が出た入力の名前。
# 変異テストは、まずこの入力だけを比べ、検出できなければ全入力へ広げる(DiffHarness::Mutation.detect)。
# 古くなっても(ソースや入力が変わっても)検出の強さは落ちず、遅くなるだけ。作り直し: `ruby --disable-gems -Ilib -Itest test/diff_main.rb mutate-hints`。
module DiffMutationHints
  TABLE = {
    "span-end-off-by-one" => ["examples/arithmetic.lm", "examples/functions.lm"],
    "token-type-le-as-ge" => ["lexer/operators.lm"],
    "column-counts-bytes-not-scalars" => ["examples/arithmetic.lm", "examples/functions.lm"],
    "unexpected-char-text-cut-to-1-byte" => ["lexer/unexpected_multibyte.lm", "lexer/unexpected_emoji.lm"],
    "crlf-newline-is-one-byte" => ["lexer/crlf.lm"],
    "escape-hash-not-accepted" => ["lexer/escapes.lm"],
    "unterminated-reports-outermost-quote" => ["lexer/unterminated_nested.lm"],
    "invalid-utf8-position-off-by-one" => ["lexer/invalid_utf8_after_multibyte.lm"],
    "integer-truncated-at-40-digits" => ["lexer/huge_integer.lm"],
    "inspect-interp-hash-not-escaped" => ["examples/strings.lm", "examples/lines/main.lm"],
    "json-line-column-swapped" => ["examples/arithmetic.lm", "examples/functions.lm"],
    "keyword-while-is-identifier" => ["examples/functions.lm", "lexer/keywords_and_identifiers.lm"],
    "binary-left-assoc-becomes-right" => ["parser/left_assoc_sub.lm", "parser/non_assoc_relational.lm"],
    "binary-sub-parsed-as-add" => ["parser/left_assoc_sub.lm"],
    "unary-minus-as-plus" => ["parser/unary_stack.lm"],
    "non-associative-chain-allowed" => ["parser/non_assoc_relational.lm"],
    "span-join-uses-first-end" => ["examples/arithmetic.lm", "examples/functions.lm"],
    "paren-span-excludes-parens" => ["parser/paren_span.lm"],
    "empty-block-span-ends-at-terminator-end" => ["parser/if_empty_branches.lm"],
    "string-escape-n-not-decoded" => ["parser/string_escapes.lm"],
    "elsif-without-else-block" => ["parser/if_elsif_chain.lm"],
    "type-application-arguments-replaced-by-call-arguments" => ["examples/functions.lm", "examples/strings.lm"],
    "function-type-params-dropped" => ["parser/def_function_type.lm"],
    "lowercase-type-param-accepted" => ["parser/def_generic_lowercase_param.lm"],
    "diagnostic-code-p003-as-p001" => ["parser/extra_after_expression.lm"],
    "integer-parsed-in-radix-8" => ["parser/huge_integer.lm"],
    "json-int-value-as-number" => ["examples/arithmetic.lm", "examples/functions.lm"],
    "text-str-not-inspected" => ["examples/strings.lm", "parser/string_escapes.lm"],
    "struct-new-span-ends-at-name" => ["parser/struct_new_multiline.lm"],
    "enum-type-params-dropped" => ["parser/enum_generic.lm"],
    "case-else-arm-gets-a-pattern" => ["parser/case_with_else_and_bindings.lm", "parser/case_empty_arm_bodies.lm"],
    "case-empty-arm-span-uses-empty-body" => ["parser/case_empty_arm_bodies.lm"],
    "case-underscore-pattern-allowed" => ["parser/case_underscore_pattern.lm"],
    "case-paren-span-not-rewrapped" => ["parser/case_in_parens.lm"],
    "do-block-params-dropped" => ["parser/do_block_two_params.lm", "parser/do_block_on_call.lm"],
    "call-block-span-ignored" => ["parser/do_block_on_call.lm"],
    "qualified-name-joined-with-dot" => ["parser/qualified_nested_module_call.lm"],
    "qualified-space-before-colons-allowed" => ["parser/qualified_space_before_colons.lm"],
    "module-lowercase-name-accepted" => ["parser/module_lowercase_name.lm"],
    "require-interpolation-allowed" => ["parser/require_interpolated.lm"],
    "impl-for-not-required" => ["parser/impl_missing_for.lm"],
    "defer-without-do-accepted" => ["parser/defer_without_do.lm"],
    "json-enum-params-missing" => ["parser/enum_generic.lm"],
    "json-impl-interface-key-renamed" => ["parser/impl_def.lm"],
    "json-require-value-missing" => ["parser/require_stmt.lm"],
    "text-case-else-label-changed" => ["parser/case_with_else_and_bindings.lm", "parser/case_empty_arm_bodies.lm"]
  }.freeze

  # 変異の名前に対する入力名の一覧(無ければ空)。
  def self.for(name) = TABLE.fetch(name, [])
end
