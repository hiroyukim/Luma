# frozen_string_literal: true

require "minitest/autorun" unless defined?(Minitest::Test)
require "enum_helpers"

# Issue #16 受け入れ条件: enum・case/in の構文エラー(codeを検査)と `ast --json` の形。
# 根拠: ADR 0016 第2節(パターンの形)、ADR 0018(構文の暫定選択)、ADR 0009(P004/P005/P006)。
class EnumParserErrorsM6Test < Minitest::Test
  include EnumHelpers

  # ADR 0016: 入れ子のパターンとリテラルのパターンは初版に含めない。`_` は腕の先頭に置けない。
  def test_rejects_nested_and_literal_patterns_and_wildcard_head
    head = "#{SHAPE}def f(s: Shape): Int\n  case s\n"
    assert_equal "LUMA-P005", parse_error_of("#{head}  in Circle(Rect(1, 2))\n    0\n  end\nend\n").code
    assert_equal "LUMA-P005", parse_error_of("#{head}  in Circle(1)\n    0\n  end\nend\n").code
    assert_equal "LUMA-P005", parse_error_of("#{head}  in 1\n    0\n  end\nend\n").code
    diag = parse_error_of("#{head}  in _\n    0\n  end\nend\n")
    assert_equal "LUMA-P005", diag.code
    assert_includes diag.message, "else"
  end

  # ADR 0016: else は最後の腕。後ろに腕が続くと end が無いとして拒否する。
  def test_else_must_be_last
    text = "#{SHAPE}def f(s: Shape): Int\n  case s\n  else\n    0\n  in Empty\n    1\n  end\nend\n"
    assert_equal "LUMA-P004", parse_error_of(text).code
  end

  def test_missing_end_of_case_is_p004_and_missing_pattern_separator_is_p005
    assert_equal "LUMA-P004", parse_error_of("#{SHAPE}def f(s: Shape): Int\n  case s\n  in Empty\n    0\nend\n").code
    assert_equal "LUMA-P005", parse_error_of("#{SHAPE}def f(s: Shape): Int\n  case s\n  in Empty 0\n  end\nend\n").code
  end

  def test_enum_declaration_errors
    assert_equal "LUMA-P004", parse_error_of("enum E\n  A\n").code
    assert_equal "LUMA-P005", parse_error_of("enum E\n  A(\n  end\n").code
    # `enum Option[T]` は ADR 0019 で有効になった(型パラメータ)。空・小文字の型パラメータは構文エラー。
    assert_equal "LUMA-P005", parse_error_of("enum Option[]\n  None\nend\n").code
    assert_equal "LUMA-P006", parse_error_of("def f: Int\n  enum E\n    A\n  end\n  0\nend\n").code
  end

  # `ast --json` は木を type と name で出す。ノードを種類で探す補助。
  def find_nodes(node, type)
    [node, *node[:children].flat_map { |child| find_nodes(child, type) }].select { |n| n[:type] == type }
  end

  def ast_json(text) = Luma::ASTPrinter.new(source(text)).to_h(parse(text))

  def test_ast_json_has_enum_nodes
    root = ast_json("#{SHAPE}def f(s: Shape): Int\n  0\nend\n")
    assert_equal(["Shape"], find_nodes(root, "EnumDef").map { |n| n[:name] })
    assert_equal(%w[Circle Rect Empty], find_nodes(root, "VariantDecl").map { |n| n[:name] })
    assert_equal %w[Int Int Int], find_nodes(find_nodes(root, "EnumDef").first, "TypeRef").map { |n| n[:name] }.first(3)
  end

  def test_ast_json_has_case_arm_and_pattern_nodes
    text = "#{SHAPE}def f(s: Shape): Int\n  case s\n  in Circle(r)\n    r\n  else\n    0\n  end\nend\n"
    root = ast_json(text)
    assert_equal 1, find_nodes(root, "Case").length
    assert_equal 2, find_nodes(root, "CaseArm").length
    pattern = find_nodes(root, "Pattern").first
    assert_equal ["Circle", %w[r]], [pattern[:name], pattern[:children].map { |c| c[:name] }]
  end
end
