# frozen_string_literal: true

# rubocop:disable Lint/InterpolationCheck -- 対象言語のソースを単引用符のRuby文字列で書くため

require "minitest/autorun" unless defined?(Minitest::Test)
require "m4_helpers"
require "json"

# Issue #14 受け入れ条件1(構文): 文字列リテラルと補間のAST。根拠: compiler_blueprint 3.6(文字列)、ADR 0012。
class ParserM5Test < Minitest::Test
  include M4Helpers

  def expr(text) = parse(text).expression

  def error_of(text)
    parse(text)
    flunk "expected a CompileError"
  rescue Luma::CompileError => e
    e.diagnostic
  end

  def test_plain_string_is_str_node
    node = expr('"hi"')
    assert_instance_of Luma::AST::Str, node
    assert_equal "hi", node.value
    assert_equal [0, 4], [node.span.start_byte, node.span.end_byte]
  end

  def test_empty_string
    assert_equal "", expr('""').value
  end

  # 3.6: エスケープ \n \t \r \" \\ \#{ の復号。
  def test_escapes_are_decoded
    assert_equal "\n\t\r\"\\#", expr('"\\n\\t\\r\\"\\\\\\#"').value
    assert_equal "\#{x}", expr('"\\#{x}"').value
  end

  def test_string_value_is_frozen_utf8
    value = expr('"あ"').value
    assert_predicate value, :frozen?
    assert_equal Encoding::UTF_8, value.encoding
  end

  # 3.6: #{expr} は部分の列。テキストはStr、式はそのままのノード。
  def test_interpolation_parts_in_source_order
    node = expr('"a#{x}b#{1 + 2}"')
    assert_instance_of Luma::AST::Interp, node
    assert_equal(%w[Str Var Str Add], node.parts.map { |p| p.class.name.split("::").last })
    assert_equal [0, 16], [node.span.start_byte, node.span.end_byte]
    assert_equal "Interp(Str(\"a\"), Var(x), Str(\"b\"), Add(Int(1), Int(2)))", node.to_s
  end

  def test_interpolation_only
    node = expr('"#{7}"')
    assert_instance_of Luma::AST::Interp, node
    assert_equal 1, node.parts.length
  end

  def test_string_in_binary_expression_and_call_args
    assert_instance_of Luma::AST::Call, expr('bytesize("a")')
    assert_instance_of Luma::AST::Add, expr('"a" + "b"') # 構文は通る。型検査がT001にする
  end

  def test_nested_string_in_interpolation
    node = expr('"x#{"y#{1}"}"')
    assert_instance_of Luma::AST::Interp, node
    assert_instance_of Luma::AST::Interp, node.parts[1]
  end

  def test_multiline_program_with_string_statement
    program = parse("def main: Int\n  s = \"a\#{1}\"\n  bytesize(s)\nend\n")
    assert_equal 1, program.items.length
  end

  # 診断: 空の補間、補間内の余分なトークン。
  def test_empty_interpolation_is_p001
    assert_equal "LUMA-P001", error_of('"#{}"').code
  end

  def test_extra_token_in_interpolation_is_p005
    diag = error_of('"#{1 2}"')
    assert_equal "LUMA-P005", diag.code
    assert_equal [5, 6], [diag.primary_span.start_byte, diag.primary_span.end_byte]
  end

  # ADR 0007: ast --json に value を出す。
  def test_json_has_value_for_str
    src = source('"a\\n"')
    json = Luma::ASTPrinter.new(src).to_h(Luma::Parser.new(Luma::Lexer.new(src).tokens).parse.expression)
    assert_equal(%W[Str a\n], [json[:type], json[:value]])
  end

  def test_json_interp_children_are_parts
    src = source('"a#{x}"')
    json = Luma::ASTPrinter.new(src).to_h(Luma::Parser.new(Luma::Lexer.new(src).tokens).parse.expression)
    assert_equal "Interp", json[:type]
    assert_equal(%w[Str Var], json[:children].map { |c| c[:type] })
  end
end

# rubocop:enable Lint/InterpolationCheck
